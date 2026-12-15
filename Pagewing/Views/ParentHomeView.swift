import SwiftUI
import PagewingCore

struct ParentHomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.pw) private var pw
    @Environment(\.dismiss) private var dismiss
    @State private var addingChild = false
    @State private var changingPIN = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        PWLogoMark(size: 52)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Family overview").font(PWFont.title2).foregroundStyle(pw.ink)
                            Text(overview).font(PWFont.caption).foregroundStyle(pw.inkSoft)
                        }
                    }
                    .padding(.vertical, 6)
                }
                Section("Readers") {
                    ForEach(model.children) { child in
                        NavigationLink {
                            ChildParentDetailView(childID: child.id)
                        } label: {
                            HStack(spacing: 12) {
                                AvatarBadge(child: child, size: 44)
                                VStack(alignment: .leading) {
                                    Text(child.firstName).font(PWFont.headline)
                                    Text("\(Level.number(child.level).title) · age \(child.age)")
                                        .font(PWFont.caption).foregroundStyle(.secondary)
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

                Section {
                    NavigationLink {
                        FamilySyncView()
                    } label: {
                        HStack {
                            Label("Family & sync", systemImage: "icloud")
                            Spacer()
                            Text(syncSummary).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text("Share the same readers with the other parent's iPhone and iPad.")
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
                    Label("Everything is stored on this iPhone or iPad, and in your own iCloud when family sync is on. No accounts, ads, analytics or tracking.", systemImage: "iphone")
                    Label("Story Studio sends only what you allow (first name, age, level, interests and your idea) to the AI service you choose.", systemImage: "wand.and.stars")
                }
                .font(.footnote)
            }
            .pwList()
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

    private var syncSummary: String {
        let sync = model.sync!
        guard sync.isAvailable || sync.demo else { return "Not set up" }
        switch sync.status {
        case .idle where sync.membership != nil: return "On"
        case .syncing: return "Syncing…"
        case .problem: return "Needs attention"
        default: return "Off"
        }
    }

    private var overview: String {
        let weekAgo = Date().addingTimeInterval(-7 * 86_400)
        let week = model.children.flatMap { model.records(for: $0.id) }.filter { $0.date > weekAgo }.count
        let readers = model.children.count
        return "\(readers) \(readers == 1 ? "reader" : "readers") · \(week) \(week == 1 ? "story" : "stories") read this week"
    }

    @ViewBuilder
    private func owedSummary(_ child: ChildProfile) -> some View {
        let b = model.balance(for: child.id)
        VStack(alignment: .trailing, spacing: 2) {
            if child.rewards.screenTimeEnabled {
                Text(RewardEngine.formatMinutes(b.minutes)).font(PWFont.subhead)
            }
            if child.rewards.moneyEnabled {
                Text(RewardEngine.formatMoney(cents: b.cents, currencyCode: child.rewards.currencyCode)).font(PWFont.subhead)
            }
        }
        .foregroundStyle(pw.primary)
    }
}

struct ChildParentDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.pw) private var pw
    @Environment(\.dismiss) private var dismiss
    let childID: UUID
    @State private var editing = false
    @State private var showScreenTime: Bool
    @State private var lastGift: LedgerEntry?
    @State private var undoProblem: String?
    @State private var payCents = 100
    @State private var confirmDelete = false

    /// `demoScreenTimeSheet`: screenshot mode opens the screen-time sheet straight away.
    init(childID: UUID, demoScreenTimeSheet: Bool = false) {
        self.childID = childID
        demoReason = demoScreenTimeSheet ? "Great reading week" : ""
        _showScreenTime = State(initialValue: demoScreenTimeSheet)
    }
    private let demoReason: String

    var body: some View {
        if let child = model.child(childID) {
            let balance = model.balance(for: childID)
            let stats = model.stats(for: child)
            List {
                Section("Owed to \(child.firstName)") {
                    if child.rewards.screenTimeEnabled {
                        LabeledContent("Screen time", value: RewardEngine.formatMinutes(max(0, balance.minutes)))
                        Button {
                            showScreenTime = true
                        } label: {
                            Label("Give, remove or mark used…", systemImage: "plus.forwardslash.minus")
                        }
                        if let gift = lastGift, model.ledger(for: childID).contains(where: { $0.id == gift.id }) {
                            HStack {
                                Label("Gave \(RewardEngine.formatMinutes(gift.minutes))" + (gift.note.isEmpty ? "" : " · \(gift.note)"),
                                      systemImage: "checkmark.circle.fill")
                                    .font(.subheadline)
                                Spacer()
                                Button("Undo") {
                                    if case .alreadyUsed(let left) = model.undoScreenTimeGift(gift.id) {
                                        undoProblem = "Some of it was already used. \(RewardEngine.formatMinutes(left)) is left; use Remove to take that back."
                                    } else {
                                        lastGift = nil
                                    }
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                        NavigationLink {
                            ScreenTimeHistoryView(childID: childID)
                        } label: {
                            Text("Screen time history")
                        }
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
                    Text("Pagewing keeps the tally; it doesn’t unlock iOS Screen Time. Use Mark used when \(child.firstName) spends it so the balance stays right. Gifts never change stars, XP, levels or trophies.")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("Progress") {
                    LabeledContent("Level", value: Level.number(child.level).title + (child.levelLocked ? " (locked)" : ""))
                    LabeledContent("Stories finished", value: "\(stats.storiesFinished)")
                    LabeledContent("Words read aloud", value: "\(stats.wordsRead)")
                    LabeledContent("Stars", value: "\(stats.totalStars) (earned \(stats.starsEarned), spent \(stats.starsSpent))")
                    LabeledContent("XP", value: "\(stats.xp)")
                    LabeledContent("Best streak", value: "\(stats.bestStreak) days")
                    LabeledContent("Trophies", value: "\(model.trophies(for: child).count) of \(Trophy.all.count)")
                    NavigationLink {
                        ListeningParentView(childID: childID)
                    } label: {
                        LabeledContent("Reading & listening", value: child.readingLeniency?.label ?? "Automatic (\(child.effectiveLeniency.label))")
                    }
                    NavigationLink {
                        SkipPracticeParentView(childID: childID)
                    } label: {
                        LabeledContent("Skips & practice words", value: "\(model.practiceList(for: childID).filter { !$0.isMastered }.count) to practise")
                    }
                }

                Section("Reward history") {
                    let entries = model.ledger(for: childID)
                    if entries.isEmpty { Text("Nothing yet").foregroundStyle(.secondary) }
                    ForEach(entries) { e in
                        LedgerRow(entry: e, currencyCode: child.rewards.currencyCode)
                            .swipeActions {
                                if e.kind == .bonus {
                                    Button("Undo") {
                                        if case .alreadyUsed(let left) = model.undoScreenTimeGift(e.id) {
                                            undoProblem = "Some of it was already used. \(RewardEngine.formatMinutes(left)) is left; use Remove to take that back."
                                        }
                                    }
                                    .tint(pw.primary)
                                } else {
                                    Button("Delete", role: .destructive) { model.deleteLedgerEntry(e.id) }
                                }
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
            .pwList()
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
            .sheet(isPresented: $showScreenTime) {
                ScreenTimeSheet(childID: childID,
                                reason: demoReason,
                                onGave: { lastGift = $0 })
                    .pwTheme(pw)
                    .presentationDetents([.large])
            }
            .alert("Can’t undo all of it", isPresented: Binding(get: { undoProblem != nil }, set: { if !$0 { undoProblem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(undoProblem ?? "")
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
}
