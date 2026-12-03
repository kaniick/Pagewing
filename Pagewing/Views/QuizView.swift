import SwiftUI
import PagewingCore

/// One question at a time. A wrong answer can be tried again, but only first tries earn the bonus.
struct QuizView: View {
    let story: Story
    let onFinish: (_ firstTryCorrect: Int) -> Void

    @State private var index = 0
    @State private var firstTryCorrect = 0
    @State private var wrongThisQuestion: Set<Int> = []
    @State private var correctChoice: Int?
    @State private var shake = 0

    var body: some View {
        if story.questions.isEmpty {
            Color.clear.onAppear { onFinish(0) }
        } else {
            let q = story.questions[index]
            ScrollView {
                VStack(spacing: 22) {
                    Text("Question \(index + 1) of \(story.questions.count)")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 20)
                    Text(q.prompt)
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    VStack(spacing: 14) {
                        ForEach(Array(q.choices.enumerated()), id: \.offset) { i, choice in
                            Button { choose(i, question: q) } label: {
                                HStack {
                                    Text(choice)
                                        .font(.system(.title3, design: .rounded, weight: .semibold))
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                    if correctChoice == i { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.leaf) }
                                    if wrongThisQuestion.contains(i) { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.coral) }
                                }
                                .padding()
                                .frame(maxWidth: .infinity)
                                .background(background(for: i), in: RoundedRectangle(cornerRadius: 18))
                            }
                            .buttonStyle(.plain)
                            .disabled(correctChoice != nil || wrongThisQuestion.contains(i))
                        }
                    }
                    .padding(.horizontal)
                    .modifier(Shake(amount: CGFloat(shake)))
                    if !wrongThisQuestion.isEmpty && correctChoice == nil {
                        Text("Not quite. Have another go!")
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Theme.coral)
                    }
                }
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func background(for i: Int) -> Color {
        if correctChoice == i { return Theme.leaf.opacity(0.25) }
        if wrongThisQuestion.contains(i) { return Theme.coral.opacity(0.18) }
        return Color(.secondarySystemBackground)
    }

    private func choose(_ i: Int, question: Question) {
        if i == question.answer {
            if wrongThisQuestion.isEmpty { firstTryCorrect += 1 }
            correctChoice = i
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(800))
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

struct Shake: GeometryEffect {
    var amount: CGFloat
    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 8 * sin(amount * .pi * 4), y: 0))
    }
}

struct CompletionView: View {
    let result: CompletionResult
    let child: ChildProfile?
    let onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Text("🎉").font(.system(size: 80)).padding(.top, 30)
                Text("You did it!")
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                StarsView(count: result.record.stars, size: 40)
                Text("+\(result.record.xp) XP · \(result.record.wordsRead) words read")
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)

                if !result.reward.isEmpty {
                    VStack(spacing: 8) {
                        if result.reward.minutes > 0 {
                            Text("📱 +\(result.reward.minutes) minutes of screen time")
                        }
                        if result.reward.cents > 0 {
                            Text("🪙 +" + RewardEngine.formatMoney(cents: result.reward.cents, currencyCode: child?.rewards.currencyCode ?? "USD"))
                        }
                        if result.reward.bonus {
                            Text("First-try bonus included!").foregroundStyle(Theme.leaf)
                        }
                    }
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(Theme.sun.opacity(0.2), in: RoundedRectangle(cornerRadius: 20))
                } else if result.reward.capped {
                    note("You’ve reached today’s reward limit. Great reading!")
                } else if result.reward.reread {
                    note("Rereading is great practice! New stories earn rewards.")
                }

                if let level = result.leveledUpTo {
                    let lv = Level.number(level)
                    VStack(spacing: 6) {
                        Text(lv.emoji).font(.system(size: 54))
                        Text("Level up! You’re now \(lv.title)").font(.system(.title2, design: .rounded, weight: .heavy))
                    }
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(Theme.accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 20))
                }

                ForEach(result.newTrophies) { trophy in
                    HStack {
                        Text(trophy.emoji).font(.system(size: 40))
                        VStack(alignment: .leading) {
                            Text("New trophy: \(trophy.name)").font(.system(.headline, design: .rounded))
                            Text(trophy.detail).font(.system(.subheadline, design: .rounded)).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding()
                    .background(.background, in: RoundedRectangle(cornerRadius: 16))
                }

                if !result.newAvatars.isEmpty {
                    Text("New avatars unlocked: " + result.newAvatars.map(\.emoji).joined(separator: " "))
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                }

                Button("Back to my stories", action: onDone)
                    .buttonStyle(BigButtonStyle(color: Theme.leaf))
                    .padding(.vertical, 20)
            }
            .padding(.horizontal)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(.headline, design: .rounded))
            .multilineTextAlignment(.center)
            .padding()
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
    }
}
