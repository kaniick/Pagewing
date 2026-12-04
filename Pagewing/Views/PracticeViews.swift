import SwiftUI
import PagewingCore

/// The kid's Practice tab: skipped words as cards, with progress toward mastery.
struct PracticeTab: View {
    @Environment(AppModel.self) private var model
    @Environment(\.pw) private var pw
    @Environment(\.horizontalSizeClass) private var sizeClass
    let childID: UUID
    let onStart: (Set<String>?) -> Void

    var body: some View {
        let words = model.practiceList(for: childID)
        let todo = words.filter { !$0.isMastered }
        VStack(alignment: .leading, spacing: PWSpace.l) {
            if words.isEmpty {
                PWCard {
                    Label("Words you skip while reading show up here so you can practise them. None yet. Nice reading!",
                          systemImage: "sparkles")
                        .font(PWFont.callout).foregroundStyle(pw.inkSoft)
                }
            } else {
                PWCard(fill: pw.skipFill.opacity(pw.isDark ? 1 : 0.55), stroke: pw.skipInk.opacity(0.3)) {
                    HStack(spacing: PWSpace.m) {
                        Image(systemName: "mic.fill").font(.system(size: 20, weight: .bold)).foregroundStyle(pw.onPrimary)
                            .frame(width: 48, height: 48).background(pw.primary, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(todo.count) \(todo.count == 1 ? "word" : "words") to practise").font(PWFont.headline).foregroundStyle(pw.ink)
                            Text("Say each word, then spell it. Get both right on 3 different days to master it: +\(Practice.masteryXP) XP and \(Practice.masteryStars) ⭐.")
                                .font(PWFont.caption).foregroundStyle(pw.inkSoft)
                        }
                    }
                }
                if !todo.isEmpty {
                    Button { onStart(nil) } label: { Label("Practise my words", systemImage: "mic.fill") }
                        .buttonStyle(PWButtonStyle())
                }
                PWSectionHeader(title: "Practice words", trailing: "\(words.count - todo.count) of \(words.count) mastered")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: sizeClass == .regular ? 3 : 2), spacing: 12) {
                    ForEach(words) { w in
                        Button { onStart([w.word]) } label: { PracticeCard(word: w, spelling: model.child(childID)?.spellingEnabled ?? true) }
                            .buttonStyle(.plain)
                            .disabled(w.isMastered)
                    }
                }
            }
        }
    }
}

struct PracticeCard: View {
    @Environment(\.pw) private var pw
    let word: PracticeWord
    var spelling = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if word.isMastered { PWBadge(text: "Mastered", kind: .done) } else { SkippedChip(text: "\(word.skipCount)×", size: 12) }
                Spacer()
                if word.addedByParent { Image(systemName: "person.fill").font(.caption).foregroundStyle(pw.inkSoft).accessibilityLabel("Added by a grown-up") }
            }
            Text(word.display).font(PWFont.ui(26, .bold, relativeTo: .title)).foregroundStyle(pw.ink).lineLimit(1).minimumScaleFactor(0.6)
            if !word.sentence.isEmpty {
                Text(word.sentence).font(PWFont.caption).foregroundStyle(pw.inkSoft).lineLimit(2)
            } else {
                Text(" ").font(PWFont.caption)
            }
            PracticeProgress(word: word, spelling: spelling)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(pw.surface, in: RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous).strokeBorder(word.isMastered ? pw.success.opacity(0.5) : pw.border))
        .opacity(word.isMastered ? 0.75 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(word.display), \(word.isMastered ? "mastered" : progressLabel), skipped \(word.skipCount) times")
    }

    private var progressLabel: String {
        spelling ? "said \(word.saySuccesses) of 3, spelled \(word.spellSuccesses) of 3" : "said \(word.saySuccesses) of 3"
    }
}

/// 🗣 2/3  ✏️ 1/3 with little bars, for cards and the practice screen.
struct PracticeProgress: View {
    @Environment(\.pw) private var pw
    let word: PracticeWord
    var spelling = true

    var body: some View {
        HStack(spacing: 12) {
            item("🗣", word.saySuccesses, "Say")
            if spelling { item("✏️", word.spellSuccesses, "Spell") }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spelling ? "Said \(word.saySuccesses) of 3, spelled \(word.spellSuccesses) of 3" : "Said \(word.saySuccesses) of 3")
    }

    private func item(_ icon: String, _ n: Int, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(icon).font(.system(size: 13))
            Text("\(n)/\(PracticeWord.sessionsToMaster)").font(PWFont.ui(13, .semibold, relativeTo: .caption)).foregroundStyle(pw.ink)
        }
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(n >= 3 ? pw.readFill : pw.tint, in: Capsule())
    }
}

/// Practice one word at a time: say it (on-device speech), then spell it by filling in missing letters.
/// Each counts once per practice session; mastery needs both in 3 separate sessions.
struct PracticeSessionView: View {
    enum Step: Equatable { case say, spell, done }

    /// Screenshot setup, built from the demo family so nothing is set up in a task.
    struct Demo {
        let word: PracticeWord
        let child: ChildProfile
        let step: Step
    }

    @Environment(AppModel.self) private var model
    @Environment(\.pw) private var pw
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .title) private var typeScale: CGFloat = 1
    let childID: UUID
    let only: Set<String>?
    let demo: Demo?

    @State private var sessionID = UUID()
    @State private var queue: [UUID] = []
    @State private var index = 0
    @State private var step: Step = .say
    @State private var feedback: String?
    @State private var micMessage: String?
    @State private var speech = SpeechReader()
    @State private var speaker = WordSpeaker()
    @State private var active = false
    // Spelling
    @State private var puzzle: SpellPuzzle?
    @State private var filled: [Character?] = []
    @State private var usedTiles: Set<Int> = []
    @State private var misses = 0
    @State private var shakes: [Int: Int] = [:]

    init(childID: UUID, only: Set<String>?, demo: Demo? = nil) {
        self.childID = childID
        self.only = only
        self.demo = demo
        if let demo {
            _queue = State(initialValue: [demo.word.id])
            _step = State(initialValue: demo.step)
            if demo.step != .say {
                let p = Spelling.puzzle(word: demo.word.display, level: demo.child.level, spellSuccesses: demo.word.spellSuccesses,
                                        maxBlanks: demo.child.maxSpellingBlanks, seed: 7)
                _puzzle = State(initialValue: p)
                _filled = State(initialValue: demo.step == .done ? p.answer.map { Optional($0) } : Array(repeating: nil, count: p.blanks.count))
                _feedback = State(initialValue: demo.step == .done ? "You spelled it! ✏️ \(demo.word.spellSuccesses + 1) of 3" : nil)
                if demo.step == .done {
                    _usedTiles = State(initialValue: Set(p.tiles.indices.filter { p.answer.contains(p.tiles[$0]) }))
                }
            }
        }
    }

    private var child: ChildProfile? { model.child(childID) }
    private var spellingOn: Bool { child?.spellingEnabled ?? true }

    private var current: PracticeWord? {
        guard queue.indices.contains(index) else { return nil }
        return model.practiceList(for: childID).first { $0.id == queue[index] }
    }

    var body: some View {
        VStack(spacing: PWSpace.l) {
            header
            if let w = current {
                ScrollView {
                    VStack(spacing: PWSpace.l) {
                        stepper
                        if step == .say { sayCard(w) } else { spellCard(w) }
                        PracticeProgress(word: progressWord(w), spelling: spellingOn)
                    }
                    .padding(.vertical, 4)
                }
                controls(w)
            } else {
                Spacer()
                Text("🎉").font(.system(size: 64))
                Text(queue.isEmpty ? "No words to practise right now." : "All done for today!").font(PWFont.title).foregroundStyle(pw.ink)
                Text("Come back another day. Each word needs 3 good tries on different days.").font(PWFont.callout)
                    .foregroundStyle(pw.inkSoft).multilineTextAlignment(.center)
                Button("Back") { dismiss() }.buttonStyle(PWButtonStyle())
                Spacer()
            }
        }
        .padding()
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
        .background(PWBackground())
        .task { await begin() }
        .onDisappear { stop() }
    }

    private var header: some View {
        HStack {
            Button { stop(); dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(pw.ink)
                    .frame(width: 44, height: 44).background(pw.surface, in: Circle()).overlay(Circle().strokeBorder(pw.border))
            }
            .accessibilityLabel("Close")
            Spacer()
            Text("Practice").font(PWFont.headline).foregroundStyle(pw.ink)
            Spacer()
            Text(queue.isEmpty ? "" : "\(min(index + 1, queue.count))/\(queue.count)").font(PWFont.subhead).foregroundStyle(pw.inkSoft).frame(width: 44)
        }
    }

    /// "1 Say · 2 Spell" step indicator.
    private var stepper: some View {
        HStack(spacing: 8) {
            stepPill("🗣", "Say it", active: step == .say, done: step != .say)
            if spellingOn {
                Rectangle().fill(pw.border).frame(width: 18, height: 2)
                stepPill("✏️", "Spell it", active: step == .spell, done: step == .done)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(step == .say ? "Step 1, say the word" : "Step 2, spell the word")
    }

    private func stepPill(_ icon: String, _ text: String, active: Bool, done: Bool) -> some View {
        HStack(spacing: 6) {
            Text(done ? "✓" : icon).font(PWFont.ui(14, .bold))
            Text(text).font(PWFont.ui(14, .semibold, relativeTo: .subheadline))
        }
        .foregroundStyle(active ? pw.onPrimary : (done ? pw.readInk : pw.ink))
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(active ? pw.primary : (done ? pw.readFill : pw.tint), in: Capsule())
    }

    private func sayCard(_ w: PracticeWord) -> some View {
        VStack(spacing: PWSpace.l) {
            PWEyebrow(text: "Say this word", color: pw.primary)
            Text(w.display).font(readingFont(54)).foregroundStyle(pw.ink)
                .padding(.horizontal, 22).padding(.vertical, 8)
                .background(pw.accentSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(pw.accent, lineWidth: 3))
                .minimumScaleFactor(0.5).lineLimit(1)
            if !w.sentence.isEmpty {
                Text(w.sentence).font(PWFont.ui(19, .regular, relativeTo: .body)).foregroundStyle(pw.inkSoft).multilineTextAlignment(.center)
            }
            if let s = w.storyTitle { Text("from “\(s)”").font(PWFont.caption).foregroundStyle(pw.inkSoft) }
            Text(feedback ?? micMessage ?? (speech.state == .listening ? "Listening…" : " "))
                .font(PWFont.headline).foregroundStyle(feedback != nil ? pw.ink : pw.inkSoft).multilineTextAlignment(.center)
            if micMessage != nil && spellingOn {
                Button("Spell it instead") { startSpelling(w) }.buttonStyle(PWButtonStyle(kind: .secondary, expand: false))
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .background(pw.surface, in: RoundedRectangle(cornerRadius: PWRadius.sheet, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: PWRadius.sheet, style: .continuous).strokeBorder(pw.border))
    }

    @ViewBuilder
    private func spellCard(_ w: PracticeWord) -> some View {
        if let p = puzzle {
            let slot = filled.firstIndex(where: { $0 == nil })
            let hintLetter: Character? = misses >= 2 ? slot.map { p.answer[$0] } : nil
            VStack(spacing: PWSpace.l) {
                PWEyebrow(text: step == .done ? "Spelled!" : "Fill in the missing \(p.blanks.count == 1 ? "letter" : "letters")",
                          color: pw.primary)
                // The word with blanks.
                HStack(spacing: 6) {
                    ForEach(Array(p.letters.enumerated()), id: \.offset) { i, ch in
                        letterSlot(p: p, index: i, letter: ch, nextSlot: slot, hint: hintLetter)
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spokenWord(p))
                if hintLetter != nil, let slot {
                    Label("Hint: the missing letter is “\(String(p.answer[slot]))”. It’s glowing below.", systemImage: "lightbulb.fill")
                        .font(PWFont.subhead).foregroundStyle(pw.accentInk)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(pw.accentSoft, in: RoundedRectangle(cornerRadius: PWRadius.tile, style: .continuous))
                }
                if step == .spell {
                    // Letter tiles.
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 64 * min(typeScale, 1.4)), spacing: 10)], spacing: 10) {
                        ForEach(Array(p.tiles.enumerated()), id: \.offset) { i, t in
                            tile(i, t, glowing: hintLetter == t && !usedTiles.contains(i))
                        }
                    }
                } else if let feedback {
                    Label { Text(feedback).foregroundStyle(pw.ink) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(pw.success) }
                        .font(PWFont.headline)
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity)
            .background(pw.surface, in: RoundedRectangle(cornerRadius: PWRadius.sheet, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: PWRadius.sheet, style: .continuous).strokeBorder(step == .done ? pw.success : pw.border, lineWidth: step == .done ? 2 : 1))
        }
    }

    private func letterSlot(p: SpellPuzzle, index i: Int, letter: Character, nextSlot: Int?, hint: Character?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let blankNo = p.blanks.firstIndex(of: i)
        let placed = blankNo.flatMap { filled.indices.contains($0) ? filled[$0] : nil }
        let isNext = blankNo != nil && blankNo == nextSlot && step == .spell
        return ZStack {
            if blankNo != nil {
                shape.fill(placed != nil ? pw.readFill : pw.background)
                shape.strokeBorder(placed != nil ? pw.success : (isNext ? pw.primary : pw.inkSoft),
                                   style: StrokeStyle(lineWidth: isNext ? 3 : 2, dash: placed != nil ? [] : [6, 4]))
                if let placed {
                    Text(String(placed)).font(readingFont(40)).foregroundStyle(pw.readInk)
                } else if isNext, let hint {
                    Text(String(hint)).font(readingFont(40)).foregroundStyle(pw.inkSoft.opacity(0.45))
                } else {
                    Color.clear.accessibilityHidden(true)
                }
            } else {
                shape.fill(pw.tint)
                Text(String(letter)).font(readingFont(40)).foregroundStyle(pw.ink)
            }
        }
        .frame(maxWidth: 58, minHeight: 66 * min(typeScale, 1.4))
        .minimumScaleFactor(0.5)
    }

    private func tile(_ i: Int, _ t: Character, glowing: Bool) -> some View {
        let used = usedTiles.contains(i)
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button { place(i, t) } label: {
            Text(String(t))
                .font(readingFont(32))
                .foregroundStyle(pw.ink)
                .frame(maxWidth: .infinity, minHeight: 64 * min(typeScale, 1.4))
                .background(glowing ? pw.accentSoft : pw.surface, in: shape)
                .overlay(shape.strokeBorder(glowing ? pw.accent : pw.border, lineWidth: glowing ? 3 : 1.5))
                .shadow(color: .black.opacity(pw.isDark ? 0 : 0.06), radius: 3, y: 2)
        }
        .buttonStyle(.plain)
        .opacity(used ? 0 : 1)
        .disabled(used || step != .spell)
        .modifier(Shake(amount: CGFloat(shakes[i] ?? 0)))
        .accessibilityLabel("Letter \(String(t))")
        .accessibilityHidden(used)
    }

    private func controls(_ w: PracticeWord) -> some View {
        HStack(spacing: 8) {
            if step == .say {
                PWBarButton(icon: speech.state == .listening ? "mic.fill" : "mic", title: speech.state == .listening ? "Listening" : "Listen",
                            prominent: true, dot: speech.state == .listening) { listen() }
            } else {
                PWBarButton(icon: "textformat.abc", title: "Spell it out") { spellOut(w) }
                    .accessibilityHint("Says the letters one by one")
            }
            PWBarButton(icon: "speaker.wave.2.fill", title: "Hear word") { hear(w) }
            PWBarButton(icon: "arrow.right", title: "Next") { advance() }
        }
        .padding(6)
        .background(pw.tint.opacity(0.7), in: RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous))
    }

    /// Screenshot mode doesn't record anything, so show the spelled try on the progress pills.
    private func progressWord(_ w: PracticeWord) -> PracticeWord {
        guard demo?.step == .done else { return w }
        var copy = w
        copy.spellSessions.append(UUID())
        return copy
    }

    private func readingFont(_ size: CGFloat) -> Font {
        PWFont.reading(child?.font ?? .lexend, size: size * min(typeScale, 1.4))
    }

    private func spokenWord(_ p: SpellPuzzle) -> String {
        var parts: [String] = []
        for (i, ch) in p.letters.enumerated() {
            if let b = p.blanks.firstIndex(of: i) {
                parts.append(filled.indices.contains(b) && filled[b] != nil ? String(ch) : "blank")
            } else {
                parts.append(String(ch))
            }
        }
        return "Word: " + parts.joined(separator: ", ")
    }

    // MARK: Flow

    private func begin() async {
        guard demo == nil else { return }
        queue = model.practiceList(for: childID).filter { !$0.isMastered && (only == nil || only!.contains($0.word)) }.map(\.id)
        active = true
        speech.onWords = { words in heard(words) }
        speech.onSessionEnded = {
            guard active, step == .say, feedback == nil else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                listen()
            }
        }
        if await speech.requestPermissions(), speech.supportsOnDevice {
            listen()
        } else {
            micMessage = "Saying needs the microphone and on-device speech. A grown-up can turn them on in Settings."
        }
    }

    private func listen() {
        guard active, step == .say, let w = current, micMessage == nil else { return }
        speech.start(hints: [w.display])
    }

    private func heard(_ words: [String]) {
        guard step == .say, let w = current, feedback == nil else { return }
        guard words.map(Tokenizer.normalize).contains(where: { WordTracker.matches($0, w.word, leniency: child?.effectiveLeniency ?? .normal) }) else { return }
        speech.stop()
        let outcome = model.practiceSuccess(wordID: w.id, session: sessionID)
        switch outcome {
        case .mastered: feedback = "Mastered! +\(Practice.masteryXP) XP and \(Practice.masteryStars) ⭐"
        case .counted(let n): feedback = "Yes! 🗣 \(n) of \(PracticeWord.sessionsToMaster)"
        case .alreadyCountedThisSession: feedback = "Yes! Great saying."
        case .notFound: feedback = nil
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1200))
            if spellingOn && outcome != .mastered, let w = current { startSpelling(w) } else { advance() }
        }
    }

    private func startSpelling(_ w: PracticeWord) {
        guard let c = child else { return }
        speech.stop()
        let p = Spelling.puzzle(word: w.display, level: c.level, spellSuccesses: w.spellSuccesses,
                                maxBlanks: c.maxSpellingBlanks, seed: UInt64.random(in: 0...UInt64.max))
        puzzle = p
        filled = Array(repeating: nil, count: p.blanks.count)
        usedTiles = []
        misses = 0
        shakes = [:]
        feedback = nil
        step = .spell
        AccessibilityNotification.Announcement("Now spell it. \(spokenWord(p))").post()
    }

    private func place(_ i: Int, _ t: Character) {
        guard step == .spell, let p = puzzle, let slot = filled.firstIndex(where: { $0 == nil }) else { return }
        if p.fits(t, slot: slot) {
            filled[slot] = t
            usedTiles.insert(i)
            misses = 0
            if !filled.contains(where: { $0 == nil }) { spelled() }
        } else {
            misses += 1
            withAnimation(.default) { shakes[i, default: 0] += 1 }
            AccessibilityNotification.Announcement(misses >= 2 ? "Not quite. Hint: try \(String(p.answer[slot]))" : "Not quite, try again").post()
        }
    }

    private func spelled() {
        guard let w = current else { return }
        step = .done
        switch model.practiceSpelled(wordID: w.id, session: sessionID) {
        case .mastered: feedback = "Mastered! +\(Practice.masteryXP) XP and \(Practice.masteryStars) ⭐"
        case .counted(let n): feedback = "You spelled it! ✏️ \(n) of \(PracticeWord.sessionsToMaster)"
        default: feedback = "You spelled it!"
        }
        speaker.speak(w.display)
        AccessibilityNotification.Announcement(feedback ?? "Spelled").post()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1800))
            if step == .done { advance() }
        }
    }

    private func hear(_ w: PracticeWord) {
        speech.stop()
        speaker.speak(w.display) { if step == .say { listen() } }
    }

    private func spellOut(_ w: PracticeWord) {
        let letters = w.display.lowercased().filter(\.isLetter).map(String.init).joined(separator: ", ")
        speaker.speak(letters)
    }

    private func advance() {
        feedback = nil
        puzzle = nil
        step = .say
        index += 1
        if current != nil { listen() } else { speech.stop() }
    }

    private func stop() {
        active = false
        speech.stop()
        speaker.stop()
        speech.deactivateSession()
    }
}

/// Parent area: skip rules, star balance and the practice list for one reader.
struct SkipPracticeParentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.pw) private var pw
    let childID: UUID
    /// Screenshot mode only: show the spelling settings at the top.
    var demoScrollToSpelling = false
    @State private var newWord = ""
    @State private var confirmClear = false

    var body: some View {
        if let child = model.child(childID) {
            let stats = model.stats(for: child)
            let words = model.practiceList(for: childID)
            List {
                if demoScrollToSpelling { spellingSection(child) }
                Section {
                    Stepper(value: binding(child, \.freeSkipsPerStory), in: 0...10) {
                        LabeledContent("Free skips per story", value: "\(child.rewards.freeSkipsPerStory)")
                    }
                    Toggle("Let \(child.firstName) trade stars for skips", isOn: binding(child, \.allowBuyingSkips))
                    if child.rewards.allowBuyingSkips {
                        Stepper(value: binding(child, \.skipPackStars), in: 5...100, step: 5) {
                            LabeledContent("Price", value: "\(child.rewards.skipPackStars) ⭐")
                        }
                        Stepper(value: binding(child, \.skipPackSize), in: 1...10) {
                            LabeledContent("Skips per trade", value: "\(child.rewards.skipPackSize)")
                        }
                    }
                } header: {
                    Text("Skip word")
                } footer: {
                    Text("Free skips reset every story. Traded skips are saved for later stories. Stars spent come off the same star total used for star trophies and level-up progress (trophies already won are kept). Hear word is always unlimited.")
                }

                if !demoScrollToSpelling { spellingSection(child) }

                Section("Stars") {
                    LabeledContent("Star balance", value: "\(stats.totalStars) ⭐")
                    LabeledContent("Earned", value: "\(stats.starsEarned)")
                    LabeledContent("Spent on skips", value: "\(stats.starsSpent)")
                    LabeledContent("Saved skips", value: "\(model.wallet(for: childID).bankedSkips)")
                    ForEach(model.starSpends(for: childID).prefix(5)) { s in
                        LabeledContent(s.date.formatted(date: .abbreviated, time: .shortened), value: "−\(s.stars) ⭐ → +\(s.skips) skips")
                            .font(PWFont.caption)
                    }
                }

                if !words.isEmpty {
                    Section("Most skipped") {
                        ForEach(words.sorted { $0.skipCount > $1.skipCount }.prefix(5)) { w in
                            HStack {
                                SkippedChip(text: w.display, size: 14)
                                Spacer()
                                Text("\(w.skipCount)×").font(PWFont.headline).foregroundStyle(pw.skipInk)
                            }
                        }
                    }
                }

                Section {
                    HStack {
                        TextField("Add a word to practise", text: $newWord)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit(add)
                        Button("Add", action: add).disabled(newWord.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    ForEach(words) { w in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(w.display).font(PWFont.headline)
                                if w.isMastered { PWBadge(text: "Mastered", kind: .done) }
                                if w.addedByParent { PWBadge(text: "Added", kind: .forYou) }
                                Spacer()
                                Text(child.spellingEnabled ? "🗣 \(w.saySuccesses)/3 ✏️ \(w.spellSuccesses)/3" : "🗣 \(w.saySuccesses)/3")
                                    .font(PWFont.caption).foregroundStyle(pw.inkSoft)
                            }
                            if !w.sentence.isEmpty { Text(w.sentence).font(PWFont.caption).foregroundStyle(pw.inkSoft).lineLimit(2) }
                            Text(detail(w)).font(PWFont.caption).foregroundStyle(pw.inkSoft)
                        }
                    }
                    .onDelete { idx in idx.map { words[$0].id }.forEach(model.deletePracticeWord) }
                    if !words.isEmpty {
                        Button("Clear practice list", role: .destructive) { confirmClear = true }
                    }
                } header: {
                    Text("Practice list")
                } footer: {
                    Text("Skipped words are added automatically. A word is mastered after it's said correctly in 3 separate practice sessions (+\(Practice.masteryXP) XP, +\(Practice.masteryStars) ⭐), and spelled right in 3 too when the spelling step is on.")
                }
            }
            .pwList()
            .navigationTitle("Skips & practice")
            .confirmationDialog("Clear \(child.firstName)’s practice list?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear", role: .destructive) { model.clearPractice(childID: childID) }
            }
        }
    }

    private func detail(_ w: PracticeWord) -> String {
        let story = w.storyTitle.map { " · \($0)" } ?? ""
        if w.addedByParent && w.skipCount == 0 { return "Added \(w.firstSkipped.formatted(date: .abbreviated, time: .omitted))" }
        return "Skipped \(w.skipCount)× · last \(w.lastSkipped.formatted(date: .abbreviated, time: .omitted))\(story)"
    }

    private func add() {
        if model.addPracticeWord(newWord, childID: childID) { newWord = "" }
    }

    @ViewBuilder
    private func spellingSection(_ child: ChildProfile) -> some View {
        Section {
            Toggle("Spelling step", isOn: Binding(get: { model.child(childID)?.spellingEnabled ?? true },
                                                  set: { model.setSpelling(enabled: $0, for: childID) }))
            if child.spellingEnabled {
                Stepper(value: Binding(get: { model.child(childID)?.maxSpellingBlanks ?? 3 },
                                       set: { model.setSpelling(maxBlanks: $0, for: childID) }), in: 1...10) {
                    LabeledContent("Most letters missing", value: "\(child.maxSpellingBlanks)")
                }
                HStack(spacing: 10) {
                    Text("Example").font(PWFont.caption).foregroundStyle(.secondary)
                    Text(Spelling.puzzle(word: "the", level: child.level, spellSuccesses: 0, maxBlanks: child.maxSpellingBlanks).masked)
                        .font(PWFont.reading(child.font, size: 22))
                    Text("→").foregroundStyle(.secondary)
                    Text(Spelling.puzzle(word: "through", level: child.level, spellSuccesses: 1, maxBlanks: child.maxSpellingBlanks).masked)
                        .font(PWFont.reading(child.font, size: 22))
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Spelling practice")
        } footer: {
            Text(child.spellingEnabled
                 ? "After saying a practice word, \(child.firstName) fills in missing letters from tiles. Tricky parts (like the h in “the”, silent letters and vowel teams) go first, and more letters go missing as they improve, up to the whole word. A word is mastered after saying and spelling it right in 3 separate sessions."
                 : "Practice words are mastered by saying them right in 3 separate sessions.")
        }
    }

    private func binding<T>(_ child: ChildProfile, _ key: WritableKeyPath<RewardSettings, T>) -> Binding<T> {
        Binding(get: { model.child(childID)?.rewards[keyPath: key] ?? child.rewards[keyPath: key] },
                set: { v in
                    var r = model.child(childID)?.rewards ?? child.rewards
                    r[keyPath: key] = v
                    model.updateRewards(r, for: childID)
                })
    }
}
