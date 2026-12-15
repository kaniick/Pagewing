import SwiftUI
import PagewingCore

/// Parent area: give, remove, or mark used screen time for one child. Pagewing's own balance,
/// not iOS Screen Time. Never touches stars, XP, levels or trophies.
struct ScreenTimeSheet: View {
    enum Mode: String, CaseIterable, Identifiable {
        case give = "Give", remove = "Remove", used = "Mark used"
        var id: String { rawValue }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.pw) private var pw
    @Environment(\.dismiss) private var dismiss
    let childID: UUID
    var onGave: (LedgerEntry) -> Void = { _ in }

    @State private var mode: Mode
    @State private var minutes: Int
    @State private var reason: String
    @State private var giver: String

    init(childID: UUID, mode: Mode = .give, minutes: Int = 15, reason: String = "", giver: String? = nil,
         onGave: @escaping (LedgerEntry) -> Void = { _ in }) {
        self.childID = childID
        self.onGave = onGave
        _mode = State(initialValue: mode)
        _minutes = State(initialValue: minutes)
        _reason = State(initialValue: reason)
        _giver = State(initialValue: giver ?? "")
    }

    var body: some View {
        NavigationStack {
            if let child = model.child(childID) {
                let available = max(0, model.balance(for: childID).minutes)
                let amount = mode == .give ? minutes : min(minutes, available)
                let after = mode == .give ? available + minutes : available - amount
                Form {
                    Section {
                        HStack(spacing: 14) {
                            Text("📱").font(.system(size: 34)).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(child.firstName) has \(RewardEngine.formatMinutes(available))")
                                    .font(PWFont.title2).foregroundStyle(pw.ink)
                                Text("After this: \(RewardEngine.formatMinutes(after))")
                                    .font(PWFont.subhead).foregroundStyle(pw.inkSoft)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        Picker("Action", selection: $mode) {
                            ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }

                    Section {
                        HStack(spacing: 8) {
                            ForEach(ScreenTime.presets, id: \.self) { p in
                                presetButton(p)
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                        Stepper(value: $minutes, in: 1...ScreenTime.maxPerAction) {
                            LabeledContent("Custom", value: RewardEngine.formatMinutes(minutes))
                        }
                        .accessibilityValue(RewardEngine.minutesPhrase(minutes))
                    } header: {
                        Text("How much")
                    } footer: {
                        if mode != .give && minutes > available {
                            Text(available == 0 ? "\(child.firstName) has no screen time to \(mode == .used ? "use" : "remove")."
                                 : "Only \(RewardEngine.formatMinutes(available)) available, so \(RewardEngine.formatMinutes(available)) will be \(mode == .used ? "marked used" : "removed"). The balance never goes below 0.")
                        }
                    }

                    Section {
                        TextField(mode == .used ? "What for? (e.g. Saturday cartoons)" : "Reason (optional)", text: $reason)
                            .textInputAutocapitalization(.sentences)
                        if mode == .give {
                            FlowLayout(spacing: 8, lineSpacing: 8) {
                                ForEach(ScreenTime.reasons, id: \.self) { r in
                                    Button { reason = r } label: {
                                        Text(r)
                                            .font(PWFont.ui(14, .medium, relativeTo: .subheadline))
                                            .foregroundStyle(reason == r ? pw.onPrimary : pw.tintInk)
                                            .padding(.horizontal, 12)
                                            .frame(minHeight: 36)
                                            .background(reason == r ? pw.primary : pw.tint, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(reason == r ? .isSelected : [])
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    } header: {
                        Text(mode == .used ? "Note" : "Reason")
                    }

                    if mode == .give {
                        Section {
                            Picker("From", selection: $giver) {
                                ForEach(ScreenTime.givers, id: \.self) { Text($0).tag($0) }
                            }
                            .pickerStyle(.segmented)
                        } header: {
                            Text("From")
                        } footer: {
                            Text("\(child.firstName) will see “\(ScreenTime.celebration(for: [LedgerEntry(childID: childID, kind: .bonus, minutes: minutes, givenBy: giver)]))” next time they open their profile. Doesn’t change stars, XP, levels or trophies.")
                        }
                    }

                    Section {
                        Button { confirm() } label: {
                            Text(buttonTitle(child: child, amount: amount))
                        }
                        .buttonStyle(PWButtonStyle())
                        .disabled(amount <= 0)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                }
                .navigationTitle("Screen time")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
                .onAppear { if giver.isEmpty { giver = model.lastGiver } }
            }
        }
    }

    private func presetButton(_ p: Int) -> some View {
        let selected = minutes == p
        let sign = mode == .give ? "+" : "−"
        return Button { minutes = p } label: {
            Text("\(sign)\(p)")
                .font(PWFont.ui(18, .bold, relativeTo: .headline))
                .foregroundStyle(selected ? pw.onPrimary : pw.ink)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(selected ? pw.primary : pw.surface, in: RoundedRectangle(cornerRadius: PWRadius.tile, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: PWRadius.tile, style: .continuous).strokeBorder(selected ? pw.primary : pw.border, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(mode == .give ? "Add" : "Take") \(p) minutes")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func buttonTitle(child: ChildProfile, amount: Int) -> String {
        let m = RewardEngine.formatMinutes(max(amount, 0))
        switch mode {
        case .give: return "Give \(m) to \(child.firstName)"
        case .remove: return "Remove \(m)"
        case .used: return "Mark \(m) as used"
        }
    }

    private func confirm() {
        switch mode {
        case .give:
            if let e = model.giveScreenTime(minutes: minutes, to: childID, note: reason, givenBy: giver.isEmpty ? model.lastGiver : giver) {
                onGave(e)
            }
        case .remove:
            model.deductScreenTime(minutes: minutes, from: childID, note: reason.isEmpty ? "" : reason, givenBy: giver.isEmpty ? nil : giver)
        case .used:
            model.markScreenTimeUsed(minutes: minutes, by: childID, note: reason)
        }
        dismiss()
    }
}

/// How a ledger entry is described in the parent area.
enum LedgerText {
    static func kind(_ e: LedgerEntry) -> String {
        switch e.kind {
        case .earned: "Earned reading"
        case .granted: "Screen time used"
        case .paid: "Paid out"
        case .adjustment: "Adjustment"
        case .bonus: "Given by \(e.givenBy ?? "parent")"
        case .deducted: e.givenBy.map { "Removed by \($0)" } ?? "Removed by parent"
        }
    }

    static func title(_ e: LedgerEntry) -> String {
        if !e.note.isEmpty { return e.note }
        switch e.kind {
        case .bonus: return "Bonus screen time"
        case .deducted: return "Screen time removed"
        default: return kind(e)
        }
    }
}

/// Every screen-time change for one child, newest first, with Undo on gifts.
struct ScreenTimeHistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.pw) private var pw
    let childID: UUID
    @State private var undoProblem: String?

    var body: some View {
        let entries = model.ledger(for: childID).filter { $0.minutes != 0 }
        List {
            Section {
                LabeledContent("Balance now", value: RewardEngine.formatMinutes(max(0, model.balance(for: childID).minutes)))
                    .font(PWFont.headline)
            }
            Section("History") {
                if entries.isEmpty { Text("Nothing yet").foregroundStyle(.secondary) }
                ForEach(entries) { e in
                    LedgerRow(entry: e, currencyCode: model.child(childID)?.rewards.currencyCode ?? "USD", minutesOnly: true)
                        .swipeActions {
                            if e.kind == .bonus {
                                Button("Undo") { undo(e) }.tint(pw.primary)
                            }
                        }
                }
            }
        }
        .pwList()
        .navigationTitle("Screen time history")
        .alert("Can’t undo all of it", isPresented: Binding(get: { undoProblem != nil }, set: { if !$0 { undoProblem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(undoProblem ?? "")
        }
    }

    private func undo(_ e: LedgerEntry) {
        if case .alreadyUsed(let left) = model.undoScreenTimeGift(e.id) {
            undoProblem = "Some of it was already used. \(RewardEngine.formatMinutes(left)) is left; use Remove to take that back."
        }
    }
}

/// One reward-history line: what, when, who, and the amount.
struct LedgerRow: View {
    @Environment(\.pw) private var pw
    let entry: LedgerEntry
    let currencyCode: String
    var minutesOnly = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(LedgerText.title(entry)).font(.subheadline)
                Text("\(LedgerText.kind(entry)) · \(entry.date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing) {
                if entry.minutes != 0 { Text((entry.minutes > 0 ? "+" : "−") + RewardEngine.formatMinutes(abs(entry.minutes))) }
                if entry.cents != 0 && !minutesOnly {
                    Text((entry.cents > 0 ? "+" : "−") + RewardEngine.formatMoney(cents: abs(entry.cents), currencyCode: currencyCode))
                }
            }
            .font(.subheadline.monospacedDigit().weight(entry.kind == .bonus ? .semibold : .regular))
            .foregroundStyle(entry.minutes > 0 || entry.cents > 0 ? pw.ink : .secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The child's "you got screen time!" moment, shown the next time they open their profile.
struct ScreenTimeCelebration: View {
    @Environment(\.pw) private var pw
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let gifts: [LedgerEntry]
    let balanceMinutes: Int
    let onDone: () -> Void
    @State private var pop = false

    var body: some View {
        let reason = gifts.count == 1 ? gifts[0].note : ""
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
                .onTapGesture { onDone() }
                .accessibilityHidden(true)
            VStack(spacing: PWSpace.m) {
                Text("🎉").font(.system(size: 64)).scaleEffect(pop || reduceMotion ? 1 : 0.4).accessibilityHidden(true)
                Text(ScreenTime.celebration(for: gifts))
                    .font(PWFont.title).foregroundStyle(pw.ink).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if !reason.isEmpty {
                    Text("For: \(reason)").font(PWFont.headline).foregroundStyle(pw.accentInk)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(pw.accentSoft, in: Capsule())
                }
                Label("You have \(RewardEngine.formatMinutes(balanceMinutes)) of screen time", systemImage: "iphone")
                    .font(PWFont.callout).foregroundStyle(pw.inkSoft)
                Button("Yay, thank you!") { onDone() }
                    .buttonStyle(PWButtonStyle())
                    .padding(.top, 4)
            }
            .padding(28)
            .frame(maxWidth: 420)
            .background(pw.surface, in: RoundedRectangle(cornerRadius: PWRadius.sheet, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: PWRadius.sheet, style: .continuous).strokeBorder(pw.accent, lineWidth: 3))
            .shadow(color: .black.opacity(0.18), radius: 20, y: 8)
            .padding(24)
            .scaleEffect(pop || reduceMotion ? 1 : 0.9)
            .opacity(pop || reduceMotion ? 1 : 0)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
        .onAppear {
            withAnimation(.spring(duration: 0.45, bounce: 0.4)) { pop = true }
            AccessibilityNotification.Announcement(ScreenTime.celebration(for: gifts)).post()
        }
    }
}
