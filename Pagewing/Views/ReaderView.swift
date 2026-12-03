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
    var paused = false
    var message: String?
    /// Words the child skipped or asked to hear. Shown as "helps" at the end.
    var helps: Int { hearCount }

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

    /// Screenshot mode: no microphone, cursor parked part-way through the first page.
    func beginDemo(wordsRead: Int) {
        for _ in 0..<max(0, min(wordsRead, tracker.tokens.count - 1)) { tracker.advanceByTap() }
        hearCount = 1
    }

    var overallProgress: Double {
        guard pageCount > 0 else { return 1 }
        return (Double(pageIndex) + tracker.progress) / Double(pageCount)
    }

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
        guard active, !paused, case .reading = phase, !tracker.isComplete else { return }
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
        guard active, !paused, case .reading = phase, !tracker.isComplete, !advancing else { return }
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

    /// Moves past a word the child is stuck on. Counts as a help.
    func skipWord() {
        guard tracker.current != nil else { return }
        hearCount += 1
        tracker.advanceByTap()
        if tracker.isComplete { pageDone() }
    }

    func togglePause() {
        if paused || !isListening {
            paused = false
            restartListening()
        } else {
            paused = true
            speech.stop()
            message = nil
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
    enum Demo { case reading, quiz, complete }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ScaledMetric(relativeTo: .body) private var typeScale: CGFloat = 1
    let childID: UUID
    let demo: Demo?
    @State private var story: Story
    @State private var session: ReaderSession
    @State private var showLook = false

    /// Read straight from the model so a theme picked in the Aa sheet applies at once.
    private var pw: PWTheme { model.theme(for: childID) }

    init(story: Story, childID: UUID, demo: Demo? = nil) {
        self.childID = childID
        self.demo = demo
        _story = State(initialValue: story)
        let session = ReaderSession(story: story)
        if demo == .quiz { session.phase = .quiz }
        _session = State(initialValue: session)
    }

    var body: some View {
        let child = model.child(childID)
        VStack(spacing: 0) {
            topBar
            switch session.phase {
            case .reading:
                readingBody(child: child)
            case .quiz:
                QuizView(story: story, child: child) { firstTry in
                    finish(firstTry: firstTry)
                }
            case .done(let result):
                CompletionView(result: result, child: child, helps: session.helps, durationSeconds: session.durationSeconds,
                               next: child.flatMap { model.nextStory(after: story, for: $0) },
                               onReadAgain: { restart(with: story) },
                               onNext: { restart(with: $0) },
                               onHome: { dismiss() })
            }
        }
        .background(pw.background.ignoresSafeArea())
        .pwTheme(pw)
        .task(id: ObjectIdentifier(session)) { await start() }
        .onDisappear { session.end() }
        .sheet(isPresented: $showLook) {
            ReaderLookSheet(childID: childID)
                .pwTheme(model.theme(for: childID))
                .presentationDetents([.medium, .large])
        }
    }

    private func start() async {
        switch demo {
        case .reading?: session.beginDemo(wordsRead: 9)
        case .quiz?: break
        case .complete?:
            session.beginDemo(wordsRead: 0)
            finish(firstTry: story.questions.count)
        case nil: await session.begin(allowTapMode: model.settings.allowTapToAdvance)
        }
    }

    private func finish(firstTry: Int) {
        let duration = demo == nil ? session.durationSeconds : max(story.wordCount * 60 / 52, 30)
        if let result = model.finish(story: story, childID: childID, questionCount: story.questions.count,
                                     firstTryCorrect: firstTry, hearWordCount: session.hearCount,
                                     durationSeconds: duration) {
            session.phase = .done(result)
        } else {
            dismiss()
        }
    }

    private func restart(with next: Story) {
        session.end()
        story = next
        session = ReaderSession(story: next)
    }

    private var topBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: PWSpace.m) {
                Button { session.end(); dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(pw.ink)
                        .frame(width: 40, height: 40)
                        .background(pw.surface, in: Circle())
                        .overlay(Circle().strokeBorder(pw.border))
                }
                .accessibilityLabel("Close")
                VStack(spacing: 1) {
                    Text(story.title).font(PWFont.headline).foregroundStyle(pw.ink).lineLimit(1)
                    Group {
                        if case .reading = session.phase {
                            Text("Page \(session.pageIndex + 1) of \(session.pageCount) · Level \(story.level)")
                        } else if case .quiz = session.phase {
                            Text("Quiz time")
                        } else {
                            Text("Finished!")
                        }
                    }
                    .font(PWFont.caption).foregroundStyle(pw.inkSoft)
                }
                .frame(maxWidth: .infinity)
                Button { showLook = true } label: {
                    Text("Aa")
                        .font(PWFont.ui(16, .bold, relativeTo: .body))
                        .foregroundStyle(pw.ink)
                        .frame(width: 40, height: 40)
                        .background(pw.surface, in: Circle())
                        .overlay(Circle().strokeBorder(pw.border))
                }
                .accessibilityLabel("Text and colours")
            }
            if case .reading = session.phase {
                PWProgressBar(value: session.overallProgress, height: 6)
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private func readingBody(child: ChildProfile?) -> some View {
        let wide = sizeClass == .regular
        let size = PWFont.readingSize(level: story.level, scale: child?.textScale ?? 1, wide: wide) * min(typeScale, 1.6)
        let font = child?.font ?? .lexend
        let tokens = session.tracker.tokens
        let paragraphs = Set(tokens.map(\.paragraph)).sorted()
        let currentParagraph = session.tracker.current?.paragraph ?? 0

        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: size * 0.7) {
                    if session.pageIndex == 0 && story.level <= 6 {
                        CoverArt(story: story, height: wide ? 200 : 150, corner: 18)
                    }
                    ForEach(paragraphs, id: \.self) { p in
                        paragraph(tokens: tokens, paragraph: p, font: font, size: size)
                            .id(p)
                    }
                }
                .padding(wide ? 40 : 22)
                .background(pw.surface, in: RoundedRectangle(cornerRadius: PWRadius.sheet, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: PWRadius.sheet, style: .continuous).strokeBorder(pw.border))
                .padding(.horizontal, wide ? 40 : 14)
                .padding(.vertical, 6)
                .frame(maxWidth: 940)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: currentParagraph) { _, p in
                withAnimation { proxy.scrollTo(p, anchor: .center) }
            }
        }
        controls
    }

    /// One paragraph as separate word chips so read words get a soft fill and the current word an outline.
    private func paragraph(tokens: [WordToken], paragraph p: Int, font: FontChoice, size: CGFloat) -> some View {
        let cursor = session.tracker.cursor
        let indexed = tokens.enumerated().filter { $0.element.paragraph == p }
        return FlowLayout(spacing: size * 0.12, lineSpacing: PWFont.lineGap(font, size: size) * 0.6) {
            ForEach(indexed, id: \.offset) { i, token in
                let isRead = i < cursor
                let isCurrent = i == cursor
                Text(token.display)
                    .font(PWFont.reading(font, size: size))
                    .foregroundStyle(isRead ? pw.readInk : pw.ink)
                    .padding(.horizontal, size * 0.13)
                    .padding(.vertical, size * 0.06)
                    .background(isRead ? pw.readFill : (isCurrent ? pw.accentSoft : .clear),
                                in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .strokeBorder(isCurrent ? pw.accent : .clear, lineWidth: max(2, size * 0.08)))
                    .animation(.easeOut(duration: 0.15), value: isRead)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(indexed.map { $0.element.display }.joined(separator: " "))
    }

    private var controls: some View {
        VStack(spacing: 10) {
            if let message = session.message {
                Text(message)
                    .font(PWFont.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(pw.inkSoft)
                    .padding(.horizontal)
            } else if demo == nil && session.paused {
                Text("Paused. Tap Listen when you’re ready.").font(PWFont.callout).foregroundStyle(pw.inkSoft)
            }
            HStack(spacing: 8) {
                if session.tapMode || session.permissionDenied {
                    PWBarButton(icon: "arrow.right", title: "Next word", prominent: true) { session.tapNextWord() }
                } else {
                    let listening = session.isListening || demo != nil
                    PWBarButton(icon: listening ? "pause.fill" : "mic.fill", title: listening ? "Pause" : "Listen",
                                prominent: true, dot: listening) { session.togglePause() }
                }
                PWBarButton(icon: "speaker.wave.2.fill", title: "Hear word") { session.hearWord() }
                    .disabled(session.tracker.current == nil)
                if !session.tapMode && !session.permissionDenied {
                    PWBarButton(icon: "forward.fill", title: "Skip word") { session.skipWord() }
                        .disabled(session.tracker.current == nil)
                }
            }
            .padding(6)
            .background(pw.tint.opacity(0.7), in: RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous))
            .frame(maxWidth: 640)
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }
}

/// Quick reading settings a child can change: font, text size and colour theme.
struct ReaderLookSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.pw) private var pw
    @Environment(\.dismiss) private var dismiss
    let childID: UUID

    var body: some View {
        NavigationStack {
            if let child = model.child(childID) {
                ScrollView {
                    VStack(alignment: .leading, spacing: PWSpace.l) {
                        PWEyebrow(text: "Font")
                        HStack(spacing: PWSpace.s) {
                            ForEach(FontChoice.allCases, id: \.self) { f in
                                Button { model.setReadingLook(font: f, for: childID) } label: {
                                    VStack(spacing: 4) {
                                        Text("Aa").font(PWFont.reading(f, size: 26)).foregroundStyle(pw.ink)
                                        Text(f.label).font(PWFont.caption).foregroundStyle(pw.inkSoft)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 76)
                                    .background(pw.surface, in: RoundedRectangle(cornerRadius: PWRadius.tile, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: PWRadius.tile, style: .continuous)
                                        .strokeBorder(child.font == f ? pw.primary : pw.border, lineWidth: child.font == f ? 2.5 : 1))
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(child.font == f ? .isSelected : [])
                            }
                        }
                        PWEyebrow(text: "Text size")
                        HStack {
                            Text("A").font(PWFont.ui(14, .semibold))
                            Slider(value: Binding(get: { child.textScale }, set: { model.setReadingLook(textScale: $0, for: childID) }),
                                   in: 0.8...1.5, step: 0.1)
                            Text("A").font(PWFont.ui(26, .semibold))
                        }
                        .foregroundStyle(pw.ink)
                        PWEyebrow(text: "Colours")
                        ThemePicker(selection: Binding(get: { child.theme }, set: { model.setReadingLook(theme: $0, for: childID) }))
                    }
                    .padding()
                }
                .background(PWBackground())
                .navigationTitle("Reading look")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.font(PWFont.headline) } }
            }
        }
    }
}
