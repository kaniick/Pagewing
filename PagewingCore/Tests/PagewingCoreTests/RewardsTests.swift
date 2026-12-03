import XCTest
import PagewingCore

final class RewardsTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return c
    }()

    func story(_ id: String = "s1", level: Int = 2) -> Story {
        Story(id: id, title: "T", level: level, genre: .fiction, emoji: "📖", color: "#000000", summary: "",
              pages: ["one two three four five"], questions: [Question(prompt: "q", choices: ["a", "b"], answer: 0)])
    }

    func testBaseRewardAndBonus() {
        var s = RewardSettings(screenTimeEnabled: true, moneyEnabled: true)
        s.minutesPerLevel[1] = 10
        s.centsPerLevel[1] = 20
        let plain = RewardEngine.reward(settings: s, level: 2, perfectQuiz: false, isReread: false, earnedToday: (0, 0))
        XCTAssertEqual(plain.minutes, 10)
        XCTAssertEqual(plain.cents, 20)
        let bonus = RewardEngine.reward(settings: s, level: 2, perfectQuiz: true, isReread: false, earnedToday: (0, 0))
        XCTAssertEqual(bonus.minutes, 15)
        XCTAssertEqual(bonus.cents, 30)
        XCTAssertTrue(bonus.bonus)
    }

    func testDailyCap() {
        let s = RewardSettings(screenTimeEnabled: true, moneyEnabled: true, minutesPerLevel: Array(repeating: 10, count: 12),
                               centsPerLevel: Array(repeating: 50, count: 12), firstTryBonusPercent: 0,
                               dailyMaxMinutes: 25, dailyMaxCents: 120)
        let r = RewardEngine.reward(settings: s, level: 1, perfectQuiz: false, isReread: false, earnedToday: (20, 100))
        XCTAssertEqual(r.minutes, 5)
        XCTAssertEqual(r.cents, 20)
        XCTAssertTrue(r.capped)
        let none = RewardEngine.reward(settings: s, level: 1, perfectQuiz: false, isReread: false, earnedToday: (25, 120))
        XCTAssertTrue(none.isEmpty)
    }

    func testDisabledRewardTypesEarnNothing() {
        let s = RewardSettings(screenTimeEnabled: false, moneyEnabled: false)
        XCTAssertTrue(RewardEngine.reward(settings: s, level: 5, perfectQuiz: true, isReread: false, earnedToday: (0, 0)).isEmpty)
    }

    func testRereadsEarnNothingByDefault() {
        let r = RewardEngine.reward(settings: RewardSettings(), level: 1, perfectQuiz: true, isReread: true, earnedToday: (0, 0))
        XCTAssertTrue(r.isEmpty)
        XCTAssertTrue(r.reread)
    }

    func testCompletionAddsRecordLedgerAndBalance() {
        let child = ChildProfile(firstName: "Mo", age: 5, level: 2,
                                 rewards: RewardSettings(screenTimeEnabled: true, moneyEnabled: true, firstTryBonusPercent: 50))
        var data = FamilyData(children: [child])
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let result = Completion.finish(story: story(), childID: child.id, data: &data, questionCount: 1, firstTryCorrect: 1,
                                       hearWordCount: 0, durationSeconds: 60, now: now, calendar: cal)!
        XCTAssertEqual(result.record.stars, 3)
        XCTAssertEqual(result.reward.minutes, 9)  // level 2 default 6 minutes + 50%
        XCTAssertEqual(result.reward.cents, 22)   // level 2 default 15 cents + 50%, rounded down
        XCTAssertEqual(data.ledger.count, 1)
        XCTAssertTrue(result.newTrophies.contains { $0.id == "first-story" })
        XCTAssertTrue(result.newTrophies.contains { $0.id == "perfect-quiz" })
        XCTAssertTrue(result.newTrophies.contains { $0.id == "solo-flight" })

        data.ledger.append(LedgerEntry(childID: child.id, kind: .granted, minutes: -5))
        data.ledger.append(LedgerEntry(childID: child.id, kind: .paid, cents: -22))
        let b = RewardEngine.balance(ledger: data.ledger, childID: child.id)
        XCTAssertEqual(b.minutes, 4)
        XCTAssertEqual(b.cents, 0)
        XCTAssertEqual(b.lifetimeMinutes, 9)
    }

    func testAutoLevelUp() {
        let child = ChildProfile(firstName: "Mo", age: 5, level: 2)
        var data = FamilyData(children: [child], settings: AppSettings(storiesToLevelUp: 3))
        var leveled: Int?
        for i in 1...3 {
            let r = Completion.finish(story: story("s\(i)"), childID: child.id, data: &data, questionCount: 2, firstTryCorrect: 1,
                                      hearWordCount: 1, durationSeconds: 30, calendar: cal)!
            leveled = r.leveledUpTo ?? leveled
        }
        XCTAssertEqual(leveled, 3)
        XCTAssertEqual(data.children[0].level, 3)
    }

    func testLockedLevelStays() {
        let child = ChildProfile(firstName: "Mo", age: 5, level: 2, levelLocked: true)
        var data = FamilyData(children: [child], settings: AppSettings(storiesToLevelUp: 1))
        _ = Completion.finish(story: story(), childID: child.id, data: &data, questionCount: 1, firstTryCorrect: 1,
                              hearWordCount: 0, durationSeconds: 30, calendar: cal)
        XCTAssertEqual(data.children[0].level, 2)
    }

    func testOneStarStoriesDontCountTowardLevelUp() {
        let child = ChildProfile(firstName: "Mo", age: 5, level: 2)
        var data = FamilyData(children: [child], settings: AppSettings(storiesToLevelUp: 1))
        _ = Completion.finish(story: story(), childID: child.id, data: &data, questionCount: 3, firstTryCorrect: 1,
                              hearWordCount: 0, durationSeconds: 30, calendar: cal)
        XCTAssertEqual(data.children[0].level, 2)
    }

    func testStars() {
        XCTAssertEqual(Progression.stars(firstTryCorrect: 3, questionCount: 3), 3)
        XCTAssertEqual(Progression.stars(firstTryCorrect: 2, questionCount: 4), 2)
        XCTAssertEqual(Progression.stars(firstTryCorrect: 1, questionCount: 3), 1)
    }

    func testStreaks() {
        let day: TimeInterval = 86_400
        let base = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10))!
        let dates = [base, base + day, base + 2 * day, base + 5 * day, base + 6 * day]
        let s = Progression.streaks(dates: dates, now: base + 6 * day, calendar: cal)
        XCTAssertEqual(s.best, 3)
        XCTAssertEqual(s.current, 2)
        let lapsed = Progression.streaks(dates: dates, now: base + 9 * day, calendar: cal)
        XCTAssertEqual(lapsed.current, 0)
    }

    func testAvatarsUnlockWithXP() {
        XCTAssertEqual(Avatar.unlocked(xp: 0).count, 3)
        XCTAssertTrue(Avatar.unlocked(xp: 150).contains { $0.emoji == "🦊" })
        XCTAssertEqual(Avatar.unlocked(xp: 1_000_000).count, Avatar.all.count)
    }

    func testMoneyFormat() {
        XCTAssertEqual(RewardEngine.formatMoney(cents: 125), "$1.25")
        XCTAssertEqual(RewardEngine.formatMinutes(75), "1 h 15 min")
    }

    func testFamilyRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("family.json")
        let store = FamilyStore(url: url)
        let child = ChildProfile(firstName: "Zo", age: 9, interests: ["space"])
        var data = FamilyData(children: [child])
        _ = Completion.finish(story: story(), childID: child.id, data: &data, questionCount: 1, firstTryCorrect: 1,
                              hearWordCount: 0, durationSeconds: 30, calendar: cal)
        try store.save(data)
        let loaded = store.load()
        XCTAssertEqual(loaded.children.first?.firstName, "Zo")
        XCTAssertEqual(loaded.records.count, 1)
        XCTAssertEqual(loaded.ledger.count, data.ledger.count)
    }

    func testUnreadableFileIsKept() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("family.json")
        try Data("not json".utf8).write(to: url)
        XCTAssertTrue(FamilyStore(url: url).load().children.isEmpty)
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(files.contains { $0.contains("unreadable") })
    }
}

final class CosmeticsTests: XCTestCase {
    func testOldProfilesDecodeWithDefaults() throws {
        let json = """
        {"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","firstName":"Ana","age":6,"level":3,"levelLocked":false,
         "avatar":"🦉","interests":[],"font":"lexend","textScale":1,"rewards":{"screenTimeEnabled":true,"moneyEnabled":false,
         "minutesPerLevel":[5],"centsPerLevel":[10],"firstTryBonusPercent":50,"dailyMaxMinutes":60,"dailyMaxCents":300,
         "rewardRereads":false,"currencyCode":"USD"},"createdAt":0}
        """
        let c = try JSONDecoder().decode(ChildProfile.self, from: Data(json.utf8))
        XCTAssertEqual(c.theme, .lagoon)
        XCTAssertEqual(c.ring, "plain")
        XCTAssertEqual(c.backdrop, "cream")
        XCTAssertEqual(c.font, .lexend)
    }

    func testCosmeticsUnlock() {
        XCTAssertEqual(ThemeID.allCases.count, 6)
        XCTAssertEqual(Ring.unlocked(xp: 0).count, 2)
        XCTAssertEqual(Backdrop.unlocked(xp: 0).count, 2)
        XCTAssertEqual(Ring.unlocked(xp: 1_000_000).count, Ring.all.count)
        XCTAssertEqual(Ring.named("nope").id, "plain")
    }
}
