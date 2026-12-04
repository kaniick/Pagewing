import AVFoundation
import Foundation
import Observation
import Speech

/// Listens to the child reading with Apple's on-device speech recognition.
///
/// Privacy: `requiresOnDeviceRecognition` is always on, so audio never leaves the device, and
/// nothing is recorded or saved. Only the running transcript is used, to move the highlight.
///
/// The microphone keeps running between recognition tasks (a task ends after a pause or an error),
/// and audio heard while the next task starts is queued and handed to it, so no words are lost
/// in the gap.
@MainActor
@Observable
final class SpeechReader {
    enum State: Equatable {
        case idle
        case listening
        case denied
        case unavailable(String)
    }

    private(set) var state: State = .idle
    /// Microphone loudness, 0…1, about ten times a second while listening (for the listening indicator).
    private(set) var level: Float = 0

    @ObservationIgnored var onWords: (([String]) -> Void)?
    /// The recogniser ended a task (pause, its time limit, an error or an interruption) while we still wanted to listen.
    @ObservationIgnored var onSessionEnded: (() -> Void)?

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let feed = AudioFeed()
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private let recognizer = SpeechReader.pickRecognizer()
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var tapInstalled = false
    @ObservationIgnored private var lastHints: [String] = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var interruptedWhileListening = false

    init() {
        feed.onLevel = { [weak self] value in
            Task { @MainActor in
                guard let self, self.engine.isRunning else { return }
                self.level = value
            }
        }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            Task { @MainActor in self?.interrupted(began: raw == AVAudioSession.InterruptionType.began.rawValue) }
        })
        observers.append(nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.configurationChanged() }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.configurationChanged() }
        })
    }

    /// Prefers the device's own English (best for the family's accent), then US English, then any English
    /// with an on-device model. A US-only choice fails on phones set to UK/Australian/Indian English
    /// that never downloaded the US model.
    nonisolated static func pickRecognizer() -> SFSpeechRecognizer? {
        var candidates: [Locale] = []
        let current = Locale.current
        if current.language.languageCode?.identifier == "en" { candidates.append(current) }
        for id in ["en-US", "en-GB", "en-AU", "en-CA", "en-IN", "en-NZ", "en-IE", "en-ZA", "en-SG"] {
            candidates.append(Locale(identifier: id))
        }
        for locale in candidates {
            if let r = SFSpeechRecognizer(locale: locale), r.supportsOnDeviceRecognition { return r }
        }
        return SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    }

    /// For the parent area: is offline recognition ready, and in which English.
    nonisolated static func onDeviceStatus() -> (ready: Bool, language: String) {
        let r = pickRecognizer()
        let name = r.map { Locale.current.localizedString(forIdentifier: $0.locale.identifier) ?? $0.locale.identifier } ?? "English"
        return (r?.supportsOnDeviceRecognition == true, name)
    }

    /// Asks for speech recognition and microphone access. Returns false if either is refused.
    func requestPermissions() async -> Bool {
        let speech: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard speech == .authorized else {
            state = .denied
            return false
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        if !mic { state = .denied }
        return mic
    }

    var supportsOnDevice: Bool { recognizer?.supportsOnDeviceRecognition == true }
    /// A recognition task is running right now.
    var isRecognizing: Bool { task != nil }

    /// Starts (or restarts) recognition. The microphone stays on if it already is.
    func start(hints: [String]) {
        lastHints = hints
        endTask()
        guard let recognizer, recognizer.supportsOnDeviceRecognition else {
            stopEngine()
            state = .unavailable("Offline speech isn’t set up on this device yet.")
            return
        }
        guard recognizer.isAvailable else {
            state = .unavailable("Getting ready to listen…")
            return
        }
        do {
            if !engine.isRunning { try startEngine() }
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true      // follow along word by word, not only at the end
            request.requiresOnDeviceRecognition = true      // the child's voice never leaves the device
            request.taskHint = .dictation
            request.addsPunctuation = false
            request.contextualStrings = Array(hints.prefix(100))

            generation += 1
            let current = generation
            task = recognizer.recognitionTask(with: request, resultHandler: Self.handler { [weak self] words, finished in
                guard let self, self.generation == current else { return }
                if let words, !words.isEmpty { self.onWords?(words) }
                if finished {
                    // Keep the microphone running; audio is queued until the next task starts.
                    self.endTask()
                    self.onSessionEnded?()
                }
            })
            feed.attach(request)
            state = .listening
        } catch {
            stop()
            state = .unavailable("Getting the microphone ready…")
        }
    }

    /// Stops listening and turns the microphone off. Pending results from the old task are ignored.
    func stop() {
        generation += 1
        endTask()
        stopEngine()
        if state == .listening { state = .idle }
    }

    func deactivateSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func startEngine() throws {
        let session = AVAudioSession.sharedInstance()
        // .default keeps the iPhone's automatic gain on, so quiet or far-away children are still heard
        // (.measurement turns it off, which made soft voices too faint for the recogniser).
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .duckOthers])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        let input = engine.inputNode
        if tapInstalled { input.removeTap(onBus: 0); tapInstalled = false }
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw NSError(domain: "Pagewing", code: 1, userInfo: [NSLocalizedDescriptionKey: "No microphone found."])
        }
        feed.reset(sampleRate: format.sampleRate)
        Self.installTap(on: input, format: format, feed: feed)
        tapInstalled = true
        engine.prepare()
        try engine.start()
    }

    private func stopEngine() {
        if engine.isRunning { engine.stop() }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        feed.detach(keepQueue: false)
        level = 0
    }

    private func endTask() {
        feed.detach(keepQueue: true)
        task?.cancel()
        task = nil
    }

    private func interrupted(began: Bool) {
        if began {
            guard state == .listening else { return }
            interruptedWhileListening = true
            generation += 1
            endTask()
            stopEngine()
            state = .idle
        } else if interruptedWhileListening {
            // Phone call or Siri finished: ask the owner to pick up where we left off.
            interruptedWhileListening = false
            onSessionEnded?()
        }
    }

    /// Headphones plugged in, AirPods connected, or audio services reset: rebuild the tap with the new format.
    private func configurationChanged() {
        guard state == .listening else { return }
        stop()
        start(hints: lastHints)
    }

    // Built outside the main actor: the audio tap and recogniser call back on their own queues.
    nonisolated private static func installTap(on input: AVAudioInputNode, format: AVAudioFormat, feed: AudioFeed) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            feed.push(buffer)
        }
    }

    nonisolated private static func handler(_ deliver: @escaping @MainActor ([String]?, Bool) -> Void) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let words = result?.bestTranscription.segments.map { $0.substring }
            let finished = error != nil || (result?.isFinal ?? false)
            Task { @MainActor in deliver(words, finished) }
        }
    }
}

/// Hands microphone buffers to the current recognition request, or queues them (up to a few seconds)
/// while the next request starts. Also measures loudness. Called from the audio thread.
final class AudioFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var queue: [AVAudioPCMBuffer] = []
    private var queuedFrames: AVAudioFrameCount = 0
    private var maxQueuedFrames: AVAudioFrameCount = 48_000 * 3
    private var lastLevel: CFAbsoluteTime = 0
    var onLevel: (@Sendable (Float) -> Void)?

    func reset(sampleRate: Double) {
        lock.lock(); defer { lock.unlock() }
        maxQueuedFrames = AVAudioFrameCount(sampleRate * 3)
        queue = []
        queuedFrames = 0
    }

    func attach(_ r: SFSpeechAudioBufferRecognitionRequest) {
        lock.lock(); defer { lock.unlock() }
        for b in queue { r.append(b) }
        queue = []
        queuedFrames = 0
        request = r
    }

    func detach(keepQueue: Bool) {
        lock.lock(); defer { lock.unlock() }
        request?.endAudio()
        request = nil
        if !keepQueue {
            queue = []
            queuedFrames = 0
        }
    }

    func push(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        if let request {
            request.append(buffer)
        } else if let copy = Self.copy(buffer) {
            queue.append(copy)
            queuedFrames += copy.frameLength
            while queuedFrames > maxQueuedFrames, !queue.isEmpty {
                queuedFrames -= queue.removeFirst().frameLength
            }
        }
        lock.unlock()

        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastLevel > 0.09, let data = buffer.floatChannelData, buffer.frameLength > 0 else { return }
        lastLevel = now
        let n = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<n { sum += data[0][i] * data[0][i] }
        let rms = sqrt(sum / Float(n))
        let db = 20 * log10(max(rms, 0.000_01))
        onLevel?(min(max((db + 55) / 45, 0), 1))
    }

    private static func copy(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let src = b.floatChannelData, let out = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength),
              let dst = out.floatChannelData else { return nil }
        out.frameLength = b.frameLength
        let channels = Int(b.format.channelCount)
        let frames = Int(b.frameLength)
        for c in 0..<channels {
            if b.format.isInterleaved {
                if c == 0 { dst[0].update(from: src[0], count: frames * channels) }
            } else {
                dst[c].update(from: src[c], count: frames)
            }
        }
        return out
    }
}

/// Says a word or sentence with the system voice (used by Hear word).
@MainActor
final class WordSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var completion: (() -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String, slow: Bool = true, then completion: (() -> Void)? = nil) {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        self.completion = completion
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = slow ? AVSpeechUtteranceDefaultSpeechRate * 0.8 : AVSpeechUtteranceDefaultSpeechRate
        utterance.postUtteranceDelay = 0.15
        synthesizer.speak(utterance)
    }

    func stop() {
        completion = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func finished() {
        let done = completion
        completion = nil
        done?()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }
}
