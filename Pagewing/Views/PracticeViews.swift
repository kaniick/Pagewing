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
                            Text("Say each word out loud. Get it right on 3 different days to master it: +\(Practice.masteryXP) XP and \(Practice.masteryStars) ⭐.")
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
                        Button { onStart([w.word]) } label: { PracticeCard(word: w) }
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
            HStack(spacing: 5) {
                ForEach(0..<PracticeWord.sessionsToMaster, id: \.self) { i in
                    Image(systemName: i < word.successes ? "star.fill" : "star")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(i < word.successes ? pw.accent : pw.border)
                }
                Spacer()
                Text("\(word.successes)/\(PracticeWord.sessionsToMaster)").font(PWFont.caption).foregroundStyle(pw.inkSoft)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(pw.surface, in: RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous).strokeBorder(word.isMastered ? pw.success.opacity(0.5) : pw.border))
        .opacity(word.isMastered ? 0.75 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(word.display), \(word.isMastered ? "mastered" : "\(word.successes) of 3, skipped \(word.skipCount) times")")
    }
}

/// Say-the-word practice with the same on-device recogniser as reading. One success per word per session.
struct PracticeSessionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.pw) private var pw
    @Environment(\.dismiss) private var dismiss
    let childID: UUID
    let only: Set<String>?
    var demo = false

    @State private var sessionID = UUID()
    @State private var queue: [UUID] = []
    @State private var index = 0
    @State private var feedback: String?
    @State private var correct = false
    @State private var micMessage: String?
    @State private var speech = SpeechReader()
    @State private var speaker = WordSpeaker()
    @State private var active = false

    private var current: PracticeWord? {
        guard queue.indices.contains(index) else { return nil }
        return model.practiceList(for: childID).first { $0.id == queue[index] }
    }

    var body: some View {
        VStack(spacing: PWSpace.l) {
            HStack {
                Button { stop(); dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(pw.ink)
                        .frame(width: 40, height: 40).background(pw.surface, in: Circle()).overlay(Circle().strokeBorder(pw.border))
                }
                .accessibilityLabel("Close")
                Spacer()
                Text("Practice").font(PWFont.headline).foregroundStyle(pw.ink)
                Spacer()
                Text(queue.isEmpty ? "" : "\(min(index + 1, queue.count))/\(queue.count)").font(PWFont.subhead).foregroundStyle(pw.inkSoft).frame(width: 40)
            }
            if let w = current {
                Spacer(minLength: 0)
                VStack(spacing: PWSpace.l) {
                    PWEyebrow(text: "Say this word", color: pw.primary)
                    Text(w.display).font(PWFont.ui(54, .bold, relativeTo: .largeTitle)).foregroundStyle(correct ? pw.readInk : pw.ink)
                        .padding(.horizontal, 22).padding(.vertical, 8)
                        .background(correct ? pw.readFill : pw.accentSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(correct ? pw.success : pw.accent, lineWidth: 3))
                        .minimumScaleFactor(0.5).lineLimit(1)
                    if !w.sentence.isEmpty {
                        Text(w.sentence).font(PWFont.ui(19, .regular, relativeTo: .body)).foregroundStyle(pw.inkSoft).multilineTextAlignment(.center)
                    }
                    if let s = w.storyTitle { Text("from “\(s)”").font(PWFont.caption).foregroundStyle(pw.inkSoft) }
                    HStack(spacing: 6) {
                        ForEach(0..<PracticeWord.sessionsToMaster, id: \.self) { i in
                            Image(systemName: i < w.successes ? "star.fill" : "star").foregroundStyle(i < w.successes ? pw.accent : pw.border)
                        }
                    }
                    .font(.system(size: 20, weight: .bold))
                    Text(feedback ?? micMessage ?? (speech.state == .listening ? "Listening…" : " "))
                        .font(PWFont.headline).foregroundStyle(correct ? pw.success : pw.inkSoft).multilineTextAlignment(.center)
                }
                .padding(28)
                .frame(maxWidth: .infinity)
                .background(pw.surface, in: RoundedRectangle(cornerRadius: PWRadius.sheet, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: PWRadius.sheet, style: .continuous).strokeBorder(pw.border))
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    PWBarButton(icon: speech.state == .listening ? "mic.fill" : "mic", title: speech.state == .listening ? "Listening" : "Listen",
                                prominent: true, dot: speech.state == .listening) { listen() }
                    PWBarButton(icon: "speaker.wave.2.fill", title: "Hear word") { hear(w) }
                    PWBarButton(icon: "arrow.right", title: "Next") { advance() }
                }
                .padding(6)
                .background(pw.tint.opacity(0.7), in: RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous))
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
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .background(PWBackground())
        .task { await begin() }
        .onDisappear { stop() }
    }

    private func begin() async {
        queue = model.practiceList(for: childID).filter { !$0.isMastered && (only == nil || only!.contains($0.word)) }.map(\.id)
        guard !demo else { return }
        active = true
        speech.onWords = { words in heard(words) }
        speech.onSessionEnded = {
            guard active, !correct else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                listen()
            }
        }
        if await speech.requestPermissions(), speech.supportsOnDevice {
            listen()
        } else {
            micMessage = "Practice needs the microphone and on-device speech. A grown-up can turn them on in Settings."
        }
    }

    private func listen() {
        guard active, let w = current, micMessage == nil else { return }
        speech.start(hints: [w.display])
    }

    private func heard(_ words: [String]) {
        guard let w = current, !correct else { return }
        guard words.map(Tokenizer.normalize).contains(where: { WordTracker.matches($0, w.word) }) else { return }
        correct = true
        speech.stop()
        switch model.practiceSuccess(wordID: w.id, session: sessionID) {
        case .mastered: feedback = "Mastered! +\(Practice.masteryXP) XP and \(Practice.masteryStars) ⭐"
        case .counted(let n): feedback = "Yes! \(n) of \(PracticeWord.sessionsToMaster). See you next time for another star."
        case .alreadyCountedThisSession: feedback = "Yes! Already counted today."
        case .notFound: feedback = nil
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1600))
            advance()
        }
    }

    private func hear(_ w: PracticeWord) {
        speech.stop()
        speaker.speak(w.display) { listen() }
    }

    private func advance() {
        correct = false
        feedback = nil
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
    @State private var newWord = ""
    @State private var confirmClear = false

    var body: some View {
        if let child = model.child(childID) {
            let stats = model.stats(for: child)
            let words = model.practiceList(for: childID)
            List {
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
                                Text("\(w.successes)/\(PracticeWord.sessionsToMaster)").font(PWFont.caption).foregroundStyle(pw.inkSoft)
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
                    Text("Skipped words are added automatically. A word is mastered after it's said correctly in 3 separate practice sessions (+\(Practice.masteryXP) XP, +\(Practice.masteryStars) ⭐).")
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

    private func binding<T>(_ child: ChildProfile, _ key: WritableKeyPath<RewardSettings, T>) -> Binding<T> {
        Binding(get: { model.child(childID)?.rewards[keyPath: key] ?? child.rewards[keyPath: key] },
                set: { v in
                    var r = model.child(childID)?.rewards ?? child.rewards
                    r[keyPath: key] = v
                    model.updateRewards(r, for: childID)
                })
    }
}
