import SwiftUI
import PagewingCore

/// Drives one reading of a story: listening, highlighting, Hear word, then the quiz.
@MainActor
@Observable
final class ReaderSession {
    enum Phase { case reading, quiz, done(CompletionResult) }

    let story: Story
    private(set) var pageIndex = 0
    private(set) var tracker: WordTracker
    private(set) var hearCount = 0
    var phase: Phase = .reading
    var permissionDenied = false
    var tapMode = false
    var message: String?

    let speech = SpeechReader()
    @ObservationIgnored private let speaker = WordSpeaker()
    @ObservationIgnored private let started = Date()
    @ObservationIgnored private var failedRestarts = 0
    @ObservationIgnored private var active = false
    @ObservationIgnored private var advancing = false

    init(story: Story) {
        self.story = story
        self.tracker = WordTracker(page: story.pages.first ?? "", names: story.names)
    }

    var pageCount: Int { story.pages.count }
    var isListening: Bool { speech.state == .listening }
    var durationSeconds: Int { Int(Date().timeIntervalSince(started)) }

    func begin(allowTapMode: Bool) async {
        active = true
        speech.onWords = { [weak self] words in self?.heard(words) }
        speech.onSessionEnded = { [weak self] in self?.sessionEnded() }
        let ok = await speech.requestPermissions()
        guard active else { return }
        if !ok {
            permissionDenied = true
            tapMode = allowTapMode
            message = allowTapMode
                ? "Microphone is off, so tap Next word as you read."
                : "Pagewing needs the microphone and speech recognition to follow along. A grown-up can turn them on in Settings."
            return
        }
        if !speech.supportsOnDevice {
            tapMode = allowTapMode
            message = allowTapMode
                ? "This device can’t recognise speech offline, so tap Next word as you read."
                : "This device can’t recognise speech offline. A grown-up can turn on Tap to advance in the parent area."
            return
        }
        listen()
    }

    func end() {
        active = false
        speech.stop()
        speaker.stop()
        speech.deactivateSession()
    }

    func listen() {
        guard active, case .reading = phase, !tracker.isComplete else { return }
        tracker.beginSession()
        let hints = Array(Set(tracker.tokens.map { $0.display.trimmingCharacters(in: .punctuationCharacters) }))
        speech.start(hints: hints + story.names)
        if case .unavailable(let why) = speech.state { message = why } else { message = nil }
    }

    private func heard(_ words: [String]) {
        guard case .reading = phase else { return }
        let before = tracker.cursor
        tracker.update(transcript: words)
        if tracker.cursor != before { failedRestarts = 0 }
        if tracker.isComplete { pageDone() }
    }

    private func sessionEnded() {
        guard active, case .reading = phase, !tracker.isComplete, !advancing else { return }
        failedRestarts += 1
        if failedRestarts > 4 {
            message = "Tap the microphone to keep reading."
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            self.listen()
        }
    }

    /// Says the current word slowly. Listening pauses so the app doesn't hear itself,
    /// and the next thing the child says counts for that word.
    func hearWord() {
        guard let word = tracker.current else { return }
        hearCount += 1
        tracker.markHeard()
        speech.stop()
        let clean = word.display.trimmingCharacters(in: .punctuationCharacters.union(.symbols).union(.whitespaces))
        speaker.speak(clean) { [weak self] in
            guard let self, !self.tapMode, !self.permissionDenied else { return }
            self.failedRestarts = 0
            self.listen()
        }
    }

    func tapNextWord() {
        tracker.advanceByTap()
        if tracker.isComplete { pageDone() }
    }

    func restartListening() {
        failedRestarts = 0
        listen()
    }

    private func pageDone() {
        guard !advancing else { return }
        advancing = true
        speech.stop()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            self.advancing = false
            guard self.active else { return }
            if self.pageIndex + 1 < self.story.pages.count {
                self.pageIndex += 1
                self.tracker = WordTracker(page: self.story.pages[self.pageIndex], names: self.story.names)
                if !self.tapMode && !self.permissionDenied { self.listen() }
            } else {
                self.speech.deactivateSession()
                self.phase = .quiz
            }
        }
    }
}

struct ReaderView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    let story: Story
    let childID: UUID
    @State private var session: ReaderSession

    init(story: Story, childID: UUID) {
        self.story = story
        self.childID = childID
        _session = State(initialValue: ReaderSession(story: story))
    }

    var body: some View {
        let child = model.child(childID)
        VStack(spacing: 0) {
            topBar
            switch session.phase {
            case .reading:
                readingBody(child: child)
            case .quiz:
                QuizView(story: story) { firstTry in
                    if let result = model.finish(story: story, childID: childID, questionCount: story.questions.count,
                                                 firstTryCorrect: firstTry, hearWordCount: session.hearCount,
                                                 durationSeconds: session.durationSeconds) {
                        session.phase = .done(result)
                    } else {
                        dismiss()
                    }
                }
            case .done(let result):
                CompletionView(result: result, child: child) { dismiss() }
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .task { await session.begin(allowTapMode: model.settings.allowTapToAdvance) }
        .onDisappear { session.end() }
    }

    private var topBar: some View {
        HStack {
            Button { session.end(); dismiss() } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 30)).foregroundStyle(.secondary)
            }
            .accessibilityLabel("Close")
            Spacer()
            Text(story.title)
                .font(.system(.headline, design: .rounded))
                .lineLimit(1)
            Spacer()
            if case .reading = session.phase {
                Text("\(session.pageIndex + 1)/\(session.pageCount)")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 40)
            } else {
                Color.clear.frame(width: 40, height: 1)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func readingBody(child: ChildProfile?) -> some View {
        let wide = sizeClass == .regular
        let size = Theme.readingSize(level: story.level, scale: child?.textScale ?? 1, wide: wide)
        let font = child?.font ?? .standard
        let tokens = session.tracker.tokens
        let paragraphs = Set(tokens.map(\.paragraph)).sorted()
        let currentParagraph = session.tracker.current?.paragraph ?? 0

        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: size * 0.8) {
                    if session.pageIndex == 0 || story.level <= 6 {
                        CoverArt(story: story, height: wide ? 220 : 160, corner: 24)
                    }
                    ForEach(paragraphs, id: \.self) { p in
                        Text(attributed(tokens: tokens, paragraph: p))
                            .font(Theme.readingFont(font, size: size))
                            .lineSpacing(Theme.lineSpacing(font, size: size))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(p)
                    }
                }
                .padding(.horizontal, wide ? 48 : 20)
                .padding(.vertical)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: currentParagraph) { _, p in
                withAnimation { proxy.scrollTo(p, anchor: .center) }
            }
        }
        ProgressView(value: session.tracker.progress)
            .tint(Theme.leaf)
            .padding(.horizontal)
        controls
    }

    private func attributed(tokens: [WordToken], paragraph: Int) -> AttributedString {
        var out = AttributedString()
        let cursor = session.tracker.cursor
        for (i, token) in tokens.enumerated() where token.paragraph == paragraph {
            var word = AttributedString(token.display)
            if i < cursor {
                word.foregroundColor = Theme.leaf.opacity(0.95)
            } else if i == cursor {
                word.backgroundColor = Theme.highlight
                word.foregroundColor = .black
            } else {
                word.foregroundColor = .primary
            }
            out += word
            out += AttributedString(" ")
        }
        return out
    }

    private var controls: some View {
        VStack(spacing: 10) {
            if let message = session.message {
                Text(message)
                    .font(.system(.callout, design: .rounded))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
            }
            HStack(spacing: 16) {
                micIndicator
                Button {
                    session.hearWord()
                } label: {
                    Label("Hear word", systemImage: "speaker.wave.2.fill")
                }
                .buttonStyle(BigButtonStyle(color: Theme.coral))
                .disabled(session.tracker.current == nil)
                if session.tapMode {
                    Button {
                        session.tapNextWord()
                    } label: {
                        Label("Next word", systemImage: "arrow.right")
                    }
                    .buttonStyle(BigButtonStyle(color: Theme.accent))
                }
            }
        }
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var micIndicator: some View {
        if !session.tapMode && !session.permissionDenied {
            Button {
                session.restartListening()
            } label: {
                Image(systemName: session.isListening ? "mic.fill" : "mic.slash.fill")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                    .background(Circle().fill(session.isListening ? Theme.leaf : Color.gray))
                    .symbolEffect(.pulse, isActive: session.isListening)
            }
            .accessibilityLabel(session.isListening ? "Listening" : "Start listening")
        }
    }
}
