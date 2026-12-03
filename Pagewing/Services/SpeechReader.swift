import AVFoundation
import Foundation
import Observation
import Speech

/// Listens to the child reading with Apple's on-device speech recognition.
///
/// Privacy: `requiresOnDeviceRecognition` is always on, so audio never leaves the device, and
/// nothing is recorded or saved. Only the running transcript is used, to move the highlight.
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

    @ObservationIgnored var onWords: (([String]) -> Void)?
    /// The recogniser ended a session (silence, its time limit, or an error) while we still wanted to listen.
    @ObservationIgnored var onSessionEnded: (() -> Void)?

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var tapInstalled = false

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

    func start(hints: [String]) {
        stop()
        guard let recognizer, recognizer.supportsOnDeviceRecognition else {
            state = .unavailable("On-device speech recognition isn’t available on this device.")
            return
        }
        guard recognizer.isAvailable else {
            state = .unavailable("Speech recognition is busy. Try again in a moment.")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = true   // the child's voice never leaves the device
            request.taskHint = .dictation
            request.contextualStrings = Array(hints.prefix(100))

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                state = .unavailable("No microphone found.")
                return
            }
            Self.installTap(on: input, format: format, request: request)
            tapInstalled = true
            engine.prepare()
            try engine.start()

            generation += 1
            let current = generation
            self.request = request
            task = recognizer.recognitionTask(with: request, resultHandler: Self.handler { [weak self] words, finished in
                guard let self, self.generation == current else { return }
                if let words, !words.isEmpty { self.onWords?(words) }
                if finished {
                    self.teardown()
                    self.state = .idle
                    self.onSessionEnded?()
                }
            })
            state = .listening
        } catch {
            teardown()
            state = .unavailable("The microphone couldn’t start (\(error.localizedDescription)).")
        }
    }

    /// Stops listening. Pending results from the old session are ignored.
    func stop() {
        generation += 1
        teardown()
        if state == .listening { state = .idle }
    }

    func deactivateSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func teardown() {
        if engine.isRunning { engine.stop() }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
    }

    // Built outside the main actor: the audio tap and recogniser call back on their own queues.
    nonisolated private static func installTap(on input: AVAudioInputNode, format: AVAudioFormat, request: SFSpeechAudioBufferRecognitionRequest) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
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
