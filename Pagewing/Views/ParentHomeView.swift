import SwiftUI
import PagewingCore

struct ParentHomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var addingChild = false
    @State private var changingPIN = false

    var body: some View {
        NavigationStack {
            List {
                Section("Readers") {
                    ForEach(model.children) { child in
                        NavigationLink {
                            ChildParentDetailView(childID: child.id)
                        } label: {
                            HStack(spacing: 12) {
                                Text(child.avatar).font(.system(size: 34))
                                VStack(alignment: .leading) {
                                    Text(child.firstName).font(.headline)
                                    Text("\(Level.number(child.level).title) · age \(child.age)")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                                owedSummary(child)
                            }
                        }
                    }
                    Button { addingChild = true } label: { Label("Add a reader", systemImage: "plus.circle.fill") }
                }

                Section {
                    NavigationLink {
                        StoryStudioView()
                    } label: {
                        Label("Story Studio", systemImage: "wand.and.stars")
                    }
                    if !model.pendingStories.isEmpty {
                        Text("\(model.pendingStories.count) personalised \(model.pendingStories.count == 1 ? "story is" : "stories are") waiting for your review")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Personalised stories")
                }

                Section("Settings") {
                    let settings = model.settings
                    Stepper("Level up after \(settings.storiesToLevelUp) stories (2+ stars)",
                            value: Binding(get: { settings.storiesToLevelUp },
                                           set: { var s = model.settings; s.storiesToLevelUp = $0; model.update(settings: s) }),
                            in: 1...15)
                    Toggle(isOn: Binding(get: { settings.allowTapToAdvance },
                                         set: { var s = model.settings; s.allowTapToAdvance = $0; model.update(settings: s) })) {
                        VStack(alignment: .leading) {
                            Text("Tap to advance")
                            Text("Only when the microphone is off or offline speech isn’t available. Reading isn’t checked in this mode.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Button("Change parent PIN") { changingPIN = true }
                }

                Section("Privacy") {
                    Label("Speech recognition runs on this device only. Voices are never recorded, saved or sent anywhere.", systemImage: "waveform.badge.mic")
                    Label("Everything is stored on this iPhone or iPad. No accounts, ads, analytics or tracking.", systemImage: "iphone")
                    Label("Story Studio sends only what you allow (first name, age, level, interests and your idea) to the AI service you choose.", systemImage: "wand.and.stars")
                }
                .font(.footnote)
            }
            .navigationTitle("Parent area")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $addingChild) {
                NavigationStack {
                    ChildEditorView(child: nil) { child in
                        model.upsert(child)
                        addingChild = false
                    }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { addingChild = false } } }
                }
            }
            .sheet(isPresented: $changingPIN) {
                ParentGateView(mode: .change) { changingPIN = false }
            }
        }
    }

    @ViewBuilder
    private func owedSummary(_ child: ChildProfile) -> some View {
        let b = model.balance(for: child.id)
        VStack(alignment: .trailing, spacing: 2) {
            if child.rewards.screenTimeEnabled {
                Text(RewardEngine.formatMinutes(b.minutes)).font(.subheadline.weight(.semibold))
            }
            if child.rewards.moneyEnabled {
                Text(RewardEngine.formatMoney(cents: b.cents, currencyCode: child.rewards.currencyCode)).font(.subheadline.weight(.semibold))
            }
        }
        .foregroundStyle(Theme.accent)
    }
}

struct ChildParentDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let childID: UUID
    @State private var editing = false
    @State private var grantMinutes = 15
    @State private var payCents = 100
    @State private var confirmDelete = false

    var body: some View {
        if let child = model.child(childID) {
            let balance = model.balance(for: childID)
            let stats = model.stats(for: child)
            List {
                Section("Owed to \(child.firstName)") {
                    if child.rewards.screenTimeEnabled {
                        LabeledContent("Screen time", value: RewardEngine.formatMinutes(balance.minutes))
                        Stepper("Grant \(grantMinutes) min", value: $grantMinutes, in: 5...240, step: 5)
                        HStack {
                            Button("Grant \(grantMinutes) min") { model.grant(minutes: grantMinutes, to: childID) }
                                .disabled(balance.minutes <= 0)
                            Spacer()
                            Button("Grant all") { model.grant(minutes: balance.minutes, to: childID) }
                                .disabled(balance.minutes <= 0)
                        }
                        .buttonStyle(.borderless)
                    }
                    if child.rewards.moneyEnabled {
                        LabeledContent("Pocket money", value: RewardEngine.formatMoney(cents: balance.cents, currencyCode: child.rewards.currencyCode))
                        Stepper("Pay " + RewardEngine.formatMoney(cents: payCents, currencyCode: child.rewards.currencyCode),
                                value: $payCents, in: 25...10_000, step: 25)
                        HStack {
                            Button("Mark paid") { model.pay(cents: payCents, to: childID) }
                                .disabled(balance.cents <= 0)
                            Spacer()
                            Button("Mark all paid") { model.pay(cents: balance.cents, to: childID) }
                                .disabled(balance.cents <= 0)
                        }
                        .buttonStyle(.borderless)
                    }
                    if !child.rewards.screenTimeEnabled && !child.rewards.moneyEnabled {
                        Text("Only stars, trophies and avatars are on. Turn on screen time or pocket money in Edit.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Text("Pagewing keeps the tally. Screen time isn’t unlocked automatically: use Grant when you give it.")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("Progress") {
                    LabeledContent("Level", value: Level.number(child.level).title + (child.levelLocked ? " (locked)" : ""))
                    LabeledContent("Stories finished", value: "\(stats.storiesFinished)")
                    LabeledContent("Words read aloud", value: "\(stats.wordsRead)")
                    LabeledContent("Stars", value: "\(stats.totalStars)")
                    LabeledContent("XP", value: "\(stats.xp)")
                    LabeledContent("Best streak", value: "\(stats.bestStreak) days")
                    LabeledContent("Trophies", value: "\(Progression.earnedTrophies(stats).count) of \(Trophy.all.count)")
                }

                Section("Reward history") {
                    let entries = model.ledger(for: childID)
                    if entries.isEmpty { Text("Nothing yet").foregroundStyle(.secondary) }
                    ForEach(entries) { e in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(e.note.isEmpty ? label(e.kind) : e.note).font(.subheadline)
                                Text("\(label(e.kind)) · \(e.date.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing) {
                                if e.minutes != 0 { Text((e.minutes > 0 ? "+" : "") + RewardEngine.formatMinutes(e.minutes)) }
                                if e.cents != 0 {
                                    Text((e.cents > 0 ? "+" : "−") + RewardEngine.formatMoney(cents: abs(e.cents), currencyCode: child.rewards.currencyCode))
                                }
                            }
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(e.kind == .earned ? Theme.leaf : .secondary)
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { model.deleteLedgerEntry(e.id) }
                        }
                    }
                }

                Section("Reading history") {
                    let records = model.records(for: childID)
                    if records.isEmpty { Text("No stories yet").foregroundStyle(.secondary) }
                    ForEach(records) { r in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(r.storyTitle).font(.subheadline)
                                Text("Level \(r.level) · \(r.firstTryCorrect)/\(r.questionCount) first try · \(r.hearWordCount) heard · \(r.durationSeconds / 60) min")
                                    .font(.caption).foregroundStyle(.secondary)
                                Text(r.date.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            StarsView(count: r.stars, size: 11)
                        }
                    }
                }

                Section {
                    Button("Remove \(child.firstName) and their history", role: .destructive) { confirmDelete = true }
                }
            }
            .navigationTitle(child.firstName)
            .toolbar { Button("Edit") { editing = true } }
            .sheet(isPresented: $editing) {
                NavigationStack {
                    ChildEditorView(child: child) { updated in
                        model.upsert(updated)
                        editing = false
                    }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editing = false } } }
                }
            }
            .confirmationDialog("Remove \(child.firstName)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    model.remove(childID: childID)
                    dismiss()
                }
            } message: {
                Text("This deletes their progress, reward history and personalised stories from this device.")
            }
        }
    }

    private func label(_ kind: LedgerKind) -> String {
        switch kind {
        case .earned: "Earned"
        case .granted: "Screen time granted"
        case .paid: "Paid out"
        case .adjustment: "Adjustment"
        }
    }
}
