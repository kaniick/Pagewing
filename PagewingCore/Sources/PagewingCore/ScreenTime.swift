import Foundation

/// Screen time a parent gives, takes away, or marks as used by hand. This is Pagewing's own balance
/// (not iOS Screen Time). None of it touches stars, XP, levels or trophies, and it doesn't count
/// toward the daily earning cap.
public enum ScreenTime {
    public static let presets = [5, 10, 15, 30]
    public static let maxPerAction = 600
    public static let givers = ["Mom", "Dad", "Grown-up"]
    public static let reasons = ["Chores", "Great reading week", "Helping out", "Kind to others", "Homework done"]

    /// Minutes available now (never shown below 0).
    public static func available(childID: UUID, data: FamilyData) -> Int {
        max(0, RewardEngine.balance(ledger: data.ledger, childID: childID).minutes)
    }

    /// Gives minutes. Returns the new entry, or nil for a bad amount or unknown child.
    @discardableResult
    public static func give(minutes: Int, to childID: UUID, note: String = "", givenBy: String? = nil,
                            data: inout FamilyData, now: Date = Date()) -> LedgerEntry? {
        guard (1...maxPerAction).contains(minutes), data.children.contains(where: { $0.id == childID }) else { return nil }
        let giver = givenBy?.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = LedgerEntry(childID: childID, date: now, kind: .bonus, minutes: minutes,
                                note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                                givenBy: (giver?.isEmpty ?? true) ? "Grown-up" : giver, seenByChild: false)
        data.ledger.append(entry)
        return entry
    }

    /// Takes minutes away. Clamped so the balance never goes below 0. Returns the minutes actually removed.
    @discardableResult
    public static func deduct(minutes: Int, from childID: UUID, note: String = "", givenBy: String? = nil,
                              data: inout FamilyData, now: Date = Date()) -> Int {
        let take = min(max(0, minutes), available(childID: childID, data: data))
        guard take > 0 else { return 0 }
        data.ledger.append(LedgerEntry(childID: childID, date: now, kind: .deducted, minutes: -take,
                                       note: note.trimmingCharacters(in: .whitespacesAndNewlines), givenBy: givenBy))
        return take
    }

    /// Records screen time the child used. Clamped to what's available. Returns the minutes recorded.
    @discardableResult
    public static func markUsed(minutes: Int, by childID: UUID, note: String = "",
                                data: inout FamilyData, now: Date = Date()) -> Int {
        let used = min(max(0, minutes), available(childID: childID, data: data))
        guard used > 0 else { return 0 }
        data.ledger.append(LedgerEntry(childID: childID, date: now, kind: .granted, minutes: -used,
                                       note: note.trimmingCharacters(in: .whitespacesAndNewlines)))
        return used
    }

    public enum UndoResult: Equatable, Sendable {
        case undone
        /// Some of the gift was already used; undoing all of it would go below 0. `available` can still be removed.
        case alreadyUsed(available: Int)
        case notFound
    }

    /// Takes back a manual gift. Refuses if the minutes were already used (the balance would go below 0).
    @discardableResult
    public static func undo(entryID: UUID, data: inout FamilyData) -> UndoResult {
        guard let i = data.ledger.firstIndex(where: { $0.id == entryID && $0.kind == .bonus }) else { return .notFound }
        let e = data.ledger[i]
        let left = available(childID: e.childID, data: data)
        guard left >= e.minutes else { return .alreadyUsed(available: left) }
        data.ledger.remove(at: i)
        return .undone
    }

    /// Gifts the child hasn't celebrated yet, oldest first.
    public static func unseenGifts(childID: UUID, data: FamilyData) -> [LedgerEntry] {
        data.ledger.filter { $0.childID == childID && $0.kind == .bonus && $0.seenByChild == false }.enumerated().sorted { $0.element.date != $1.element.date ? $0.element.date < $1.element.date : $0.offset < $1.offset }
            .map(\.element)
    }

    public static func markGiftsSeen(childID: UUID, data: inout FamilyData) {
        for i in data.ledger.indices where data.ledger[i].childID == childID && data.ledger[i].kind == .bonus {
            data.ledger[i].seenByChild = true
        }
    }

    /// "Mom gave you 15 minutes of Screen Time!" (several gifts are added up, per giver if they differ).
    public static func celebration(for gifts: [LedgerEntry]) -> String {
        guard !gifts.isEmpty else { return "" }
        let total = gifts.reduce(0) { $0 + $1.minutes }
        let givers = Array(Set(gifts.compactMap(\.givenBy)))
        let who: String
        if givers.count == 1, let g = givers.first, g != "Grown-up" { who = g }
        else if givers.count == 1 { who = "Your grown-up" }
        else { who = "Your grown-ups" }
        return "\(who) gave you \(RewardEngine.minutesPhrase(total)) of Screen Time!"
    }
}

public extension RewardEngine {
    /// "15 minutes", "1 minute", "1 hour 30 minutes".
    static func minutesPhrase(_ m: Int) -> String {
        let h = m / 60, r = m % 60
        let mins = r == 1 ? "1 minute" : "\(r) minutes"
        if h == 0 { return mins }
        let hours = h == 1 ? "1 hour" : "\(h) hours"
        return r == 0 ? hours : "\(hours) \(mins)"
    }
}
