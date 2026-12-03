import Foundation

public struct Reward: Sendable, Hashable {
    public var minutes: Int
    public var cents: Int
    /// The first-try bonus was applied.
    public var bonus: Bool
    /// The daily limit cut this reward down (or to nothing).
    public var capped: Bool
    /// A reread that earns nothing by the parent's setting.
    public var reread: Bool

    public init(minutes: Int = 0, cents: Int = 0, bonus: Bool = false, capped: Bool = false, reread: Bool = false) {
        self.minutes = minutes
        self.cents = cents
        self.bonus = bonus
        self.capped = capped
        self.reread = reread
    }

    public var isEmpty: Bool { minutes == 0 && cents == 0 }
}

public struct Balance: Sendable, Hashable {
    /// Screen time earned and not yet granted.
    public var minutes: Int
    /// Pocket money earned and not yet paid, in cents.
    public var cents: Int
    public var lifetimeMinutes: Int
    public var lifetimeCents: Int
}

public enum RewardEngine {
    /// What finishing a story earns, after the first-try bonus and today's limits.
    public static func reward(
        settings: RewardSettings, level: Int, perfectQuiz: Bool, isReread: Bool,
        earnedToday: (minutes: Int, cents: Int)
    ) -> Reward {
        if isReread && !settings.rewardRereads { return Reward(reread: true) }
        let multiplier = perfectQuiz ? 100 + max(0, settings.firstTryBonusPercent) : 100
        var minutes = settings.screenTimeEnabled ? settings.minutes(forLevel: level) * multiplier / 100 : 0
        var cents = settings.moneyEnabled ? settings.cents(forLevel: level) * multiplier / 100 : 0
        var capped = false
        if settings.screenTimeEnabled {
            let room = max(0, settings.dailyMaxMinutes - earnedToday.minutes)
            if minutes > room { minutes = room; capped = true }
        }
        if settings.moneyEnabled {
            let room = max(0, settings.dailyMaxCents - earnedToday.cents)
            if cents > room { cents = room; capped = true }
        }
        return Reward(minutes: minutes, cents: cents, bonus: perfectQuiz && multiplier > 100, capped: capped)
    }

    public static func earnedToday(ledger: [LedgerEntry], childID: UUID, now: Date = Date(), calendar: Calendar = .current) -> (minutes: Int, cents: Int) {
        ledger.filter { $0.childID == childID && $0.kind == .earned && calendar.isDate($0.date, inSameDayAs: now) }
            .reduce((0, 0)) { ($0.0 + $1.minutes, $0.1 + $1.cents) }
    }

    public static func balance(ledger: [LedgerEntry], childID: UUID) -> Balance {
        var b = Balance(minutes: 0, cents: 0, lifetimeMinutes: 0, lifetimeCents: 0)
        for e in ledger where e.childID == childID {
            b.minutes += e.minutes
            b.cents += e.cents
            if e.kind == .earned {
                b.lifetimeMinutes += e.minutes
                b.lifetimeCents += e.cents
            }
        }
        return b
    }

    public static func formatMoney(cents: Int, currencyCode: String = "USD") -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = currencyCode
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: Double(cents) / 100)) ?? String(format: "$%.2f", Double(cents) / 100)
    }

    public static func formatMinutes(_ minutes: Int) -> String {
        let sign = minutes < 0 ? "−" : ""
        let m = abs(minutes)
        if m >= 60 { return "\(sign)\(m / 60) h \(m % 60) min" }
        return "\(sign)\(m) min"
    }
}
