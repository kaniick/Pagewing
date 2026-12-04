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
    /// Free skips used in this story (banked skips live in the family data).
    var freeSkipsUsed = 0
    /// Token indexes skipped on the current page, for the skipped-word highlight.
    private(set) var skippedOnPage: Set<Int> = []
    /// Every word skipped in this story, in order, for the practice list.
    private(set) var skippedWords: [SkippedWord] = []
    /// Words the child skipped or asked to hear. Shown as "helps" at the end.
    var helps: Int { hearCount }

    /// How forgiving the read-along is (from the child's profile).
    private(set) var leniency: Leniency = .easy
    /// Parent setting: offer the free "I read it" button.
    private(set) var allowIReadIt = true
    /// The free "I read it" button is showing (the child has been trying this word for a bit).
    private(set) var showIReadIt = false
    /// Offline speech isn't ready on this device, so the child moves on with "I read it".
    private(set) var recognizerDown = false
    /// A short, always-positive note ("Great try! Let's keep going").
    private(set) var cheer: String?
    /// Screenshot mode: a fixed microphone level.
    var demoLevel: Float?

    let speech = SpeechReader()
    @ObservationIgnored private let speaker = WordSpeaker()
    @ObservationIgnored private let started = Date()
    @ObservationIgnored private var quickFailures = 0
    @ObservationIgnored private var taskStarted = Date()
    @ObservationIgnored private var active = false
    @ObservationIgnored private var advancing = false
    @ObservationIgnored private var stuckSince = Date()
    @ObservationIgnored private var voiceTicks = 0
    @ObservationIgnored private var monitor: Task<Void, Never>?

    init(story: Story) {
        self.story = story
        self.tracker = WordTracker(page: story.pages.first ?? "", names: story.names)
    }

    var pageCount: Int { story.pages.count }
    var isListening: Bool { speech.state == .listening }
    var level: Float { demoLevel ?? speech.level }
    var durationSeconds: Int { Int(Date().timeIntervalSince(started)) }

    /// Screenshot mode: no microphone, cursor parked part-way through the first page.
    func beginDemo(wordsRead: Int) {
        for _ in 0..<max(0, min(wordsRead, tracker.tokens.count - 1)) { tracker.advanceByTap() }
        hearCount = 1
    }

    /// Screenshot mode: the listening indicator hearing the child, with "I read it" offered.
    func beginListeningDemo(wordsRead: Int) {
        beginDemo(wordsRead: wordsRead)
        demoLevel = 0.62
        showIReadIt = true
    }

    var overallProgress: Double {
        guard pageCount > 0 else { return 1 }
        return (Double(pageIndex) + tracker.progress) / Double(pageCount)
    }

    func begin(allowTapMode: Bool, leniency: Leniency, allowIReadIt: Bool) async {
        active = true
        self.leniency = leniency
        self.allowIReadIt = allowIReadIt
        tracker.leniency = leniency
        speech.onWords = { [weak self] words in self?.heard(words) }
        speech.onSessionEnded = { [weak self] in self?.sessionEnded() }
        let ok = await speech.requestPermissions()
        guard active else { return }
        if !ok {
            permissionDenied = true
            tapMode = allowTapMode
            recognizerDown = !allowTapMode
            message = allowTapMode
                ? "Microphone is off, so tap Next word as you read."
                : "The microphone is off. Tap I read it as you go. A grown-up can turn the microphone on in Settings."
            showIReadIt = recognizerDown && allowIReadIt
            return
        }
        if !speech.supportsOnDevice {
            tapMode = allowTapMode
            recognizerDown = !allowTapMode
            message = allowTapMode
                ? "Tap Next word as you read. (Grown-ups: see Reading & listening in the parent area.)"
                : "Tap I read it as you go. (Grown-ups: offline speech isn’t set up yet; see Reading & listening in the parent area.)"
            showIReadIt = recognizerDown && allowIReadIt
            return
        }
        startMonitor()
        listen()
    }

    func end() {
        active = false
        monitor?.cancel()
        speech.stop()
        speaker.stop()
        speech.deactivateSession()
    }

    func listen() {
        guard active, !paused, case .reading = phase, !tracker.isComplete else { return }
        tracker.beginSession()
        taskStarted = Date()
        speech.start(hints: hints())
        if case .unavailable(let why) = speech.state {
            message = why
            sessionEnded()   // try again shortly
        } else {
            message = nil
        }
    }

    /// Current sentence first, then the rest of the page and the story's names.
    private func hints() -> [String] {
        let clean = { (t: WordToken) in t.display.trimmingCharacters(in: .punctuationCharacters.union(.symbols)) }
        let ahead = tracker.tokens.dropFirst(tracker.cursor).prefix(12).map(clean)
        var seen = Set<String>()
        return (ahead + tracker.tokens.map(clean) + story.names).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    private func heard(_ words: [String]) {
        guard case .reading = phase else { return }
        voiceTicks += 2
        let before = tracker.cursor
        tracker.update(transcript: words)
        if tracker.cursor != before { moved() }
        if tracker.isComplete { pageDone() }
    }

    /// A recognition task ended. Never give up: restart straight away, backing off only if tasks fail instantly.
    private func sessionEnded() {
        guard active, !paused, case .reading = phase, !tracker.isComplete, !advancing else { return }
        if Date().timeIntervalSince(taskStarted) < 1.5 { quickFailures += 1 } else { quickFailures = 0 }
        let delay = quickFailures == 0 ? 0 : min(2000, 150 * (1 << min(quickFailures, 4)))
        if quickFailures >= 6 { message = "Getting the microphone ready…" }
        Task { @MainActor in
            if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
            guard self.active, !self.paused, !self.speech.isRecognizing else { return }
            self.listen()
        }
    }

    // MARK: Stuck help

    private func moved() {
        stuckSince = Date()
        voiceTicks = 0
        showIReadIt = recognizerDown && allowIReadIt
        quickFailures = 0
        if message != nil, isListening { message = nil }
    }

    /// Watches for a child trying a word for a while: offers "I read it", then (Easy/Normal) moves on gently.
    private func startMonitor() {
        monitor?.cancel()
        monitor = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self else { return }
                guard self.active, !self.paused, !self.advancing, case .reading = self.phase, self.tracker.current != nil else { continue }
                if self.speech.level > 0.35 { self.voiceTicks += 1 }
                let trying = Date().timeIntervalSince(self.stuckSince)
                if self.allowIReadIt, !self.showIReadIt, trying >= self.leniency.iReadItAfterSeconds, self.voiceTicks >= 3 {
                    self.showIReadIt = true
                }
                if let auto = self.leniency.autoAdvanceSeconds, trying >= auto, self.voiceTicks >= 8 {
                    self.creditCurrent(cheer: "Great try! Let’s keep going ⭐")
                }
            }
        }
    }

    /// The free "I read it" tap: moves on without using a skip. Never a negative.
    func iReadIt() {
        creditCurrent(cheer: nil)
    }

    private func creditCurrent(cheer: String?) {
        guard tracker.current != nil else { return }
        tracker.advanceByTap()
        moved()
        if let cheer {
            self.cheer = cheer
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                if self.cheer == cheer { self.cheer = nil }
            }
        }
        if tracker.isComplete { pageDone() }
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
            guard let self, !self.tapMode, !self.permissionDenied, !self.recognizerDown else { return }
            self.quickFailures = 0
            self.listen()
        }
    }

    /// Moves past a word the child is stuck on (the caller has already spent a skip).
    /// The word is highlighted as skipped and goes on the practice list. Counts as a help.
    func skipWord() {
        guard tracker.current != nil else { return }
        let idx = tracker.cursor
        skippedOnPage.insert(idx)
        skippedWords.append(SkippedWord(tokens: tracker.tokens, index: idx))
        hearCount += 1
        tracker.advanceByTap()
        moved()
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
        quickFailures = 0
        moved()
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
                self.skippedOnPage = []
                self.tracker = WordTracker(page: self.story.pages[self.pageIndex], names: self.story.names, leniency: self.leniency)
                self.moved()
                if !self.tapMode && !self.permissionDenied && !self.recognizerDown { self.listen() }
            } else {
                self.speech.deactivateSession()
                self.phase = .quiz
            }
        }
    }
}

struct ReaderView: View {
    enum Demo { case reading, quiz, complete, skip, trade, listening }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ScaledMetric(relativeTo: .body) private var typeScale: CGFloat = 1
    let childID: UUID
    let demo: Demo?
    @State private var story: Story
    @State private var session: ReaderSession
    @State private var showLook = false
    @State private var showSkips = false
    @State private var practiceWords: PracticeRequest?

    /// Read straight from the model so a theme picked in the Aa sheet applies at once.
    private var pw: PWTheme { model.theme(for: childID) }

    init(story: Story, childID: UUID, demo: Demo? = nil) {
        self.childID = childID
        self.demo = demo
        _story = State(initialValue: story)
        let session = ReaderSession(story: story)
        if demo == .quiz { session.phase = .quiz }
        if demo == .listening { session.beginListeningDemo(wordsRead: 7) }
        // Screenshot setups that only touch this story's free skips (no family data needed).
        if demo == .skip {
            session.beginDemo(wordsRead: 2)
            session.freeSkipsUsed = 1
            session.skipWord()
            for _ in 0..<4 { session.tapNextWord() }
        } else if demo == .trade {
            session.beginDemo(wordsRead: 5)
            for _ in 0..<2 {
                session.freeSkipsUsed += 1
                session.skipWord()
                session.tapNextWord()
            }
        }
        _session = State(initialValue: session)
        _showSkips = State(initialValue: demo == .trade)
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
                               skipped: session.skippedWords,
                               onPractice: { practiceWords = PracticeRequest(words: Set(session.skippedWords.map(\.word))) },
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
        .sheet(isPresented: $showSkips) {
            SkipsSheet(childID: childID, freeUsed: session.freeSkipsUsed)
                .pwTheme(model.theme(for: childID))
                // Full height so the Trade button is never cut off below the fold.
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(item: $practiceWords) { req in
            PracticeSessionView(childID: childID, only: req.words).pwTheme(model.theme(for: childID))
        }
    }

    private func start() async {
        switch demo {
        case .reading?: session.beginDemo(wordsRead: 9)
        case .skip?, .trade?: break
        case .quiz?: break
        case .complete?:
            session.beginDemo(wordsRead: 0)
            finish(firstTry: story.questions.count)
        case .listening?: break
        case nil:
            let child = model.child(childID)
            await session.begin(allowTapMode: model.settings.allowTapToAdvance,
                                leniency: child?.effectiveLeniency ?? .easy, allowIReadIt: child?.showIReadIt ?? true)
        }
    }

    private func skipTapped() {
        if model.useSkip(childID: childID, freeUsed: &session.freeSkipsUsed) {
            session.skipWord()
        } else {
            showSkips = true
        }
    }

    private func finish(firstTry: Int) {
        model.recordSkips(session.skippedWords, story: story, childID: childID)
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
                    if StoryArtImages.hasArt(storyID: story.id) {
                        // A picture for every page, gently animated; crossfades as the page turns.
                        StoryArtView(storyID: story.id, pageIndex: session.pageIndex)
                            .frame(maxWidth: wide ? 620 : .infinity)
                            .frame(maxWidth: .infinity)
                    } else if session.pageIndex == 0 && story.level <= 6 {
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
                let isSkipped = session.skippedOnPage.contains(i)
                let isRead = i < cursor && !isSkipped
                let isCurrent = i == cursor
                let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                Text(token.display)
                    .font(PWFont.reading(font, size: size))
                    .foregroundStyle(isSkipped ? pw.skipInk : (isRead ? pw.readInk : pw.ink))
                    .padding(.horizontal, size * 0.13)
                    .padding(.vertical, size * 0.06)
                    .background(isSkipped ? pw.skipFill : (isRead ? pw.readFill : (isCurrent ? pw.accentSoft : .clear)), in: shape)
                    .overlay {
                        if isSkipped {
                            shape.strokeBorder(pw.skipInk, style: StrokeStyle(lineWidth: max(1.5, size * 0.06), dash: [size * 0.16, size * 0.12]))
                        } else {
                            shape.strokeBorder(isCurrent ? pw.accent : .clear, lineWidth: max(2, size * 0.08))
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if isSkipped {
                            Image(systemName: "forward.fill")
                                .font(.system(size: max(8, size * 0.3), weight: .bold))
                                .foregroundStyle(pw.skipFill)
                                .padding(3)
                                .background(pw.skipInk, in: Circle())
                                .offset(x: size * 0.18, y: -size * 0.22)
                        }
                    }
                    .animation(.easeOut(duration: 0.15), value: isRead)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(indexed.map { session.skippedOnPage.contains($0.offset) ? "\($0.element.display) (skipped)" : $0.element.display }
            .joined(separator: " "))
    }

    private var skipBudget: SkipBudget { model.skipBudget(childID: childID, freeUsed: session.freeSkipsUsed) }

    private var controls: some View {
        VStack(spacing: 10) {
            if let cheer = session.cheer {
                Label(cheer, systemImage: "star.fill")
                    .font(PWFont.callout).foregroundStyle(pw.ink)
                    .transition(.opacity)
            } else if let message = session.message {
                Text(message)
                    .font(PWFont.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(pw.inkSoft)
                    .padding(.horizontal)
            } else if demo == nil && session.paused {
                Text("Paused. Tap Listen when you’re ready.").font(PWFont.callout).foregroundStyle(pw.inkSoft)
            } else if !session.tapMode && !session.permissionDenied && skipBudget.total == 0 && !session.showIReadIt {
                Label("Out of skips. Hear word can help, or sound it out!", systemImage: "lightbulb.fill")
                    .font(PWFont.callout).foregroundStyle(pw.inkSoft)
            }
            if (session.isListening || demo == .listening || session.showIReadIt) && session.tracker.current != nil {
                HStack(spacing: 10) {
                    if session.isListening || demo == .listening {
                        ListeningIndicator(level: session.level)
                    }
                    Spacer(minLength: 0)
                    if session.showIReadIt {
                        Button { session.iReadIt() } label: {
                            Label("I read it", systemImage: "checkmark")
                                .font(PWFont.ui(16, .semibold, relativeTo: .headline))
                                .foregroundStyle(pw.accentInk)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(pw.accentSoft, in: Capsule())
                                .overlay(Capsule().strokeBorder(pw.accent, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityHint("Moves to the next word. Doesn’t use a skip.")
                    }
                }
                .frame(maxWidth: 640)
                .animation(.spring(duration: 0.3), value: session.showIReadIt)
            }
            HStack(spacing: 8) {
                if session.tapMode {
                    PWBarButton(icon: "arrow.right", title: "Next word", prominent: true) { session.tapNextWord() }
                } else if !session.permissionDenied && !session.recognizerDown {
                    let listening = session.isListening || demo != nil
                    PWBarButton(icon: listening ? "pause.fill" : "mic.fill", title: listening ? "Pause" : "Listen",
                                prominent: true, dot: listening) { session.togglePause() }
                }
                PWBarButton(icon: "speaker.wave.2.fill", title: "Hear word") { session.hearWord() }
                    .disabled(session.tracker.current == nil)
                if !session.tapMode {
                    let budget = skipBudget
                    PWBarButton(icon: "forward.fill", title: "Skip word", badge: "\(budget.total)", dimmed: budget.total == 0) { skipTapped() }
                        .disabled(session.tracker.current == nil)
                        .accessibilityLabel(budget.total == 0 ? "Skip word, none left" : "Skip word, \(budget.total) left")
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

/// "Listening" with live bars that move with the child's voice, so they know they're being heard.
struct ListeningIndicator: View {
    @Environment(\.pw) private var pw
    let level: Float

    var body: some View {
        let hearing = level > 0.35
        HStack(spacing: 8) {
            Image(systemName: "mic.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(pw.onPrimary)
                .frame(width: 28, height: 28).background(pw.primary, in: Circle())
            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<5, id: \.self) { i in
                    let shape: [Float] = [0.55, 0.8, 1, 0.8, 0.55]
                    Capsule().fill(hearing ? pw.primary : pw.inkSoft.opacity(0.5))
                        .frame(width: 4, height: CGFloat(5 + 18 * min(1, level * shape[i] * 1.3)))
                }
            }
            .frame(height: 24)
            .animation(.easeOut(duration: 0.12), value: level)
            Text(hearing ? "I hear you!" : "Listening…")
                .font(PWFont.ui(15, .semibold, relativeTo: .subheadline))
                .foregroundStyle(pw.ink)
        }
        .padding(.leading, 6).padding(.trailing, 14).padding(.vertical, 6)
        .background(pw.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(pw.border))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hearing ? "Listening, hearing you" : "Listening")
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

struct PracticeRequest: Identifiable {
    let id = UUID()
    /// nil practises every word that isn't mastered yet.
    let words: Set<String>?
}

/// Shown when the reader taps Skip with none left: trade stars for skips if allowed, or a friendly hint.
struct SkipsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.pw) private var pw
    @Environment(\.dismiss) private var dismiss
    let childID: UUID
    let freeUsed: Int

    var body: some View {
        if let child = model.child(childID) {
            let r = child.rewards
            let stats = model.stats(for: child)
            let budget = model.skipBudget(childID: childID, freeUsed: freeUsed)
            let progress = model.levelProgress(for: child)
            ScrollView {
                VStack(spacing: PWSpace.l) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(pw.skipInk)
                        .frame(width: 64, height: 64)
                        .background(pw.skipFill, in: Circle())
                    Text(budget.total == 0 ? "No skips left" : "\(budget.total) skips left")
                        .font(PWFont.title).foregroundStyle(pw.ink)
                    HStack(spacing: PWSpace.s) {
                        PWStatTile(value: "\(budget.freeLeft)", label: "free this story")
                        PWStatTile(value: "\(budget.banked)", label: "saved skips")
                        PWStatTile(value: "\(stats.totalStars) ⭐", label: "your stars")
                    }
                    switch model.canBuySkips(childID: childID) {
                    case .bought(let n):
                        tradeCard(price: r.skipPackStars, skips: n, stars: stats.totalStars, progress: progress, level: child.level)
                    case .notEnoughStars(let need, let have):
                        hint("You need \(need) ⭐ to trade for \(r.skipPackSize) skips. You have \(have). Finish more stories to earn stars!")
                    case .notAllowed:
                        hint("Skips are used up for this story. Tap Hear word, or try sounding the word out slowly. You’ve got this!")
                    }
                    Button("Keep reading") { dismiss() }.buttonStyle(PWButtonStyle(kind: .secondary))
                }
                .padding()
                .padding(.top, PWSpace.l)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(PWBackground())
        }
    }

    private func tradeCard(price: Int, skips: Int, stars: Int, progress: LevelProgress, level: Int) -> some View {
        let after = max(0, progress.stars - price)
        return VStack(alignment: .leading, spacing: PWSpace.m) {
            PWEyebrow(text: "Trade stars for skips", color: pw.accentInk)
            HStack {
                Text("\(price) ⭐").font(PWFont.title2).foregroundStyle(pw.ink)
                Image(systemName: "arrow.right").foregroundStyle(pw.inkSoft)
                Text("\(skips) skips").font(PWFont.title2).foregroundStyle(pw.ink)
            }
            Label {
                Text("Spending \(price) ⭐ will set your level progress back: Level \(level) stars go from \(progress.stars) to \(after) of \(progress.starsNeeded). Your star total drops to \(stars - price).")
                    .font(PWFont.subhead).foregroundStyle(pw.ink)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(pw.accentInk)
            }
            Label("Trophies you’ve already won stay yours. Saved skips carry over to other stories.", systemImage: "trophy.fill")
                .font(PWFont.caption).foregroundStyle(pw.inkSoft)
            Button {
                model.buySkips(childID: childID)
                dismiss()
            } label: {
                Text("Trade \(price) ⭐ for \(skips) skips")
            }
            .buttonStyle(PWButtonStyle(kind: .accent))
        }
        .padding(PWSpace.l)
        .background(pw.accentSoft, in: RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous).strokeBorder(pw.accent.opacity(0.5)))
    }

    private func hint(_ text: String) -> some View {
        Label(text, systemImage: "lightbulb.fill")
            .font(PWFont.callout).foregroundStyle(pw.ink)
            .padding(PWSpace.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(pw.tint, in: RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous))
    }
}
