import SwiftUI
import PagewingCore

/// One question at a time on a sheet card. A wrong answer can be tried again, but only first tries earn the bonus.
struct QuizView: View {
    @Environment(\.pw) private var pw
    @Environment(\.horizontalSizeClass) private var sizeClass
    let story: Story
    let child: ChildProfile?
    let onFinish: (_ firstTryCorrect: Int) -> Void

    @State private var index = 0
    @State private var firstTryCorrect = 0
    @State private var wrongThisQuestion: Set<Int> = []
    @State private var correctChoice: Int?
    @State private var shake = 0
    @State private var speaker = WordSpeaker()

    var body: some View {
        if story.questions.isEmpty {
            Color.clear.onAppear { onFinish(0) }
        } else {
            let q = story.questions[index]
            ScrollView {
                VStack(spacing: PWSpace.l) {
                    HStack(spacing: PWSpace.m) {
                        CoverArt(story: story, height: 56, width: 56, corner: 14)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("You finished the story!").font(PWFont.headline).foregroundStyle(pw.ink)
                            Text("Answer \(story.questions.count == 1 ? "a question" : "\(story.questions.count) questions") to earn your stars.")
                                .font(PWFont.caption).foregroundStyle(pw.inkSoft)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 4)

                    VStack(alignment: .leading, spacing: PWSpace.l) {
                        HStack {
                            PWEyebrow(text: "Question \(index + 1) of \(story.questions.count)", color: pw.primary)
                            Spacer()
                            progressDots
                        }
                        if let bonus = bonusText {
                            HStack(spacing: PWSpace.s) {
                                Image(systemName: "star.circle.fill").font(.system(size: 20)).foregroundStyle(pw.accent)
                                Text(bonus).font(PWFont.subhead).foregroundStyle(pw.accentInk)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(pw.accentSoft, in: RoundedRectangle(cornerRadius: PWRadius.tile, style: .continuous))
                        }
                        HStack(alignment: .top, spacing: PWSpace.m) {
                            Text(q.prompt)
                                .font(PWFont.ui(sizeClass == .regular ? 28 : 23, .bold, relativeTo: .title))
                                .foregroundStyle(pw.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Button { speaker.speak(q.prompt, slow: false) } label: {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(pw.onPrimary)
                                    .frame(width: 44, height: 44)
                                    .background(pw.primary, in: Circle())
                            }
                            .accessibilityLabel("Read the question to me")
                        }
                        VStack(spacing: 10) {
                            ForEach(Array(q.choices.enumerated()), id: \.offset) { i, choice in
                                option(i, choice, question: q)
                            }
                        }
                        .modifier(Shake(amount: CGFloat(shake)))
                        if !wrongThisQuestion.isEmpty && correctChoice == nil {
                            Label("Not quite. Have another go!", systemImage: "arrow.uturn.left")
                                .font(PWFont.subhead).foregroundStyle(pw.danger)
                        } else if correctChoice != nil {
                            Label(wrongThisQuestion.isEmpty ? "Yes! First try!" : "That’s it!", systemImage: "checkmark.circle.fill")
                                .font(PWFont.subhead).foregroundStyle(pw.success)
                        }
                    }
                    .padding(sizeClass == .regular ? 32 : 20)
                    .background(pw.surface, in: RoundedRectangle(cornerRadius: PWRadius.sheet, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: PWRadius.sheet, style: .continuous).strokeBorder(pw.border))
                    .shadow(color: .black.opacity(pw.isDark ? 0 : 0.07), radius: 14, y: 4)
                }
                .padding()
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .onDisappear { speaker.stop() }
        }
    }

    private var bonusText: String? {
        guard let r = child?.rewards, r.firstTryBonusPercent > 0, r.screenTimeEnabled || r.moneyEnabled else { return nil }
        return "Get them all right first time for a \(r.firstTryBonusPercent)% reward bonus"
    }

    private var progressDots: some View {
        HStack(spacing: 5) {
            ForEach(0..<story.questions.count, id: \.self) { i in
                Capsule().fill(i < index ? pw.success : (i == index ? pw.primary : pw.border))
                    .frame(width: i == index ? 20 : 8, height: 8)
            }
        }
        .accessibilityHidden(true)
    }

    private func option(_ i: Int, _ choice: String, question: Question) -> some View {
        let correct = correctChoice == i
        let wrong = wrongThisQuestion.contains(i)
        let letter = i < 6 ? ["A", "B", "C", "D", "E", "F"][i] : "\(i + 1)"
        return Button { choose(i, question: question) } label: {
            HStack(spacing: 14) {
                Text(letter)
                    .font(PWFont.ui(16, .bold, relativeTo: .headline))
                    .foregroundStyle(correct ? .white : (wrong ? pw.danger : pw.tintInk))
                    .frame(width: 36, height: 36)
                    .background(correct ? pw.success : (wrong ? pw.danger.opacity(0.14) : pw.tint),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(choice)
                    .font(PWFont.ui(18, .medium, relativeTo: .body))
                    .foregroundStyle(pw.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if correct { Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(pw.success) }
                if wrong { Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(pw.danger) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(correct ? pw.success.opacity(0.12) : (wrong ? pw.danger.opacity(0.07) : pw.surface),
                        in: RoundedRectangle(cornerRadius: PWRadius.tile + 2, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: PWRadius.tile + 2, style: .continuous)
                .strokeBorder(correct ? pw.success : (wrong ? pw.danger.opacity(0.5) : pw.border), lineWidth: correct ? 2 : 1.5))
        }
        .buttonStyle(.plain)
        .disabled(correctChoice != nil || wrong)
        .accessibilityLabel("\(letter). \(choice)")
    }

    private func choose(_ i: Int, question: Question) {
        if i == question.answer {
            if wrongThisQuestion.isEmpty { firstTryCorrect += 1 }
            correctChoice = i
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(900))
                if index + 1 < story.questions.count {
                    index += 1
                    correctChoice = nil
                    wrongThisQuestion = []
                } else {
                    onFinish(firstTryCorrect)
                }
            }
        } else {
            wrongThisQuestion.insert(i)
            withAnimation(.default) { shake += 1 }
        }
    }
}

struct CompletionView: View {
    @Environment(\.pw) private var pw
    let result: CompletionResult
    let child: ChildProfile?
    let helps: Int
    let durationSeconds: Int
    var skipped: [SkippedWord] = []
    var onPractice: () -> Void = {}
    let next: Story?
    let onReadAgain: () -> Void
    let onNext: (Story) -> Void
    let onHome: () -> Void

    private var headline: String {
        switch result.record.stars {
        case 3: "Brilliant reading!"
        case 2: "Great reading!"
        default: "Nice work!"
        }
    }

    private var wpm: Int {
        guard result.record.durationSeconds > 0 else { return 0 }
        return Int((Double(result.record.wordsRead) / (Double(result.record.durationSeconds) / 60)).rounded())
    }

    var body: some View {
        ScrollView {
            VStack(spacing: PWSpace.l) {
                VStack(spacing: PWSpace.s) {
                    StarsView(count: result.record.stars, size: 46).padding(.top, PWSpace.l)
                    Text(headline).font(PWFont.hero).foregroundStyle(pw.ink)
                    Text("You read “\(result.record.storyTitle)”").font(PWFont.callout).foregroundStyle(pw.inkSoft)
                        .multilineTextAlignment(.center)
                }

                if !result.reward.isEmpty {
                    VStack(spacing: 10) {
                        PWEyebrow(text: "You earned", color: pw.accentInk)
                        HStack(spacing: PWSpace.s) {
                            if result.reward.minutes > 0 {
                                PWPill(icon: "iphone", text: "+\(result.reward.minutes) min", detail: "screen time", style: .primaryOutline)
                            }
                            if result.reward.cents > 0 {
                                PWPill(icon: "dollarsign.circle.fill",
                                       text: "+" + RewardEngine.formatMoney(cents: result.reward.cents, currencyCode: child?.rewards.currencyCode ?? "USD"),
                                       style: .accentOutline)
                            }
                        }
                        if result.reward.bonus {
                            Label("First-try bonus included!", systemImage: "sparkles").font(PWFont.subhead).foregroundStyle(pw.accentInk)
                        }
                    }
                    .padding(PWSpace.l)
                    .frame(maxWidth: .infinity)
                    .background(pw.accentSoft, in: RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous).strokeBorder(pw.accent.opacity(0.45)))
                } else if result.reward.capped {
                    note("You’ve reached today’s reward limit. Great reading!")
                } else if result.reward.reread {
                    note("Rereading is great practice! New stories earn rewards.")
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    PWStatTile(value: "+\(result.record.xp)", label: "XP")
                    PWStatTile(value: "\(wpm)", label: "words/min")
                    PWStatTile(value: "\(result.record.wordsRead)", label: "words")
                    PWStatTile(value: "\(result.record.firstTryCorrect)/\(result.record.questionCount)", label: "questions")
                    PWStatTile(value: "\(helps)", label: helps == 1 ? "help" : "helps")
                    PWStatTile(value: durationText, label: "time")
                }

                if !skipped.isEmpty {
                    PWCard(stroke: pw.skipInk.opacity(0.35)) {
                        VStack(alignment: .leading, spacing: PWSpace.m) {
                            PWEyebrow(text: "Words you skipped", color: pw.skipInk)
                            FlowLayout(spacing: 8, lineSpacing: 8) {
                                ForEach(Array(Set(skipped.map(\.display))).sorted(), id: \.self) { w in
                                    SkippedChip(text: w)
                                }
                            }
                            Text("They’re on your Practice list. Say each one 3 times on different days to master it.")
                                .font(PWFont.caption).foregroundStyle(pw.inkSoft)
                            Button(action: onPractice) { Label("Practice now", systemImage: "mic.fill") }
                                .buttonStyle(PWButtonStyle(kind: .secondary))
                        }
                    }
                }

                if result.leveledUpTo != nil || !result.newTrophies.isEmpty || !result.newAvatars.isEmpty {
                    PWCard(stroke: pw.primary.opacity(0.35)) {
                        VStack(alignment: .leading, spacing: PWSpace.m) {
                            PWEyebrow(text: "Just unlocked!", color: pw.primary)
                            if let level = result.leveledUpTo {
                                let lv = Level.number(level)
                                unlockRow(lv.emoji, "Level up! You’re now \(lv.title)", "New stories are waiting on your shelf.")
                            }
                            ForEach(result.newTrophies) { t in unlockRow(t.emoji, t.name, t.detail) }
                            if !result.newAvatars.isEmpty {
                                unlockRow(result.newAvatars.map(\.emoji).joined(separator: " "), "New buddies", "Change your look from the top bar.")
                            }
                        }
                    }
                }

                VStack(spacing: 10) {
                    if let next {
                        Button { onNext(next) } label: {
                            Label("Next story: \(next.title)", systemImage: "arrow.right").lineLimit(1)
                        }
                        .buttonStyle(PWButtonStyle())
                    }
                    HStack(spacing: 10) {
                        Button(action: onReadAgain) { Label("Read again", systemImage: "arrow.counterclockwise") }
                            .buttonStyle(PWButtonStyle(kind: .secondary))
                        Button(action: onHome) { Label("Home", systemImage: "house.fill") }
                            .buttonStyle(PWButtonStyle(kind: .secondary))
                    }
                }
                .padding(.bottom, PWSpace.xl)
            }
            .padding(.horizontal)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
    }

    private var durationText: String {
        let s = result.record.durationSeconds
        return s < 60 ? "\(s)s" : "\(s / 60)m \(s % 60)s"
    }

    private func unlockRow(_ emoji: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: PWSpace.m) {
            Text(emoji).font(.system(size: 28))
                .frame(minWidth: 48, minHeight: 48)
                .background(pw.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(PWFont.headline).foregroundStyle(pw.ink)
                Text(detail).font(PWFont.caption).foregroundStyle(pw.inkSoft)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(PWFont.headline)
            .foregroundStyle(pw.ink)
            .multilineTextAlignment(.center)
            .padding()
            .frame(maxWidth: .infinity)
            .background(pw.tint, in: RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous))
    }
}
