import XCTest
@testable import PagewingCore

final class ScreenTimeTests: XCTestCase {
    private func family() -> (FamilyData, ChildProfile) {
        let child = ChildProfile(firstName: "Ava", age: 7)
        return (FamilyData(children: [child]), child)
    }

    func testGiveAddsToBalanceWithReasonAndGiver() throws {
        var (data, child) = family()
        let e = try XCTUnwrap(ScreenTime.give(minutes: 15, to: child.id, note: " Chores ", givenBy: "Mom", data: &data))
        XCTAssertEqual(e.kind, .bonus)
        XCTAssertEqual(e.note, "Chores")
        XCTAssertEqual(e.givenBy, "Mom")
        XCTAssertEqual(ScreenTime.available(childID: child.id, data: data), 15)
        XCTAssertNil(ScreenTime.give(minutes: 0, to: child.id, data: &data))
        XCTAssertNil(ScreenTime.give(minutes: 601, to: child.id, data: &data))
        XCTAssertNil(ScreenTime.give(minutes: 5, to: UUID(), data: &data))
        XCTAssertEqual(ScreenTime.give(minutes: 5, to: child.id, givenBy: "  ", data: &data)?.givenBy, "Grown-up")
    }

    func testDeductAndUseNeverGoBelowZero() {
        var (data, child) = family()
        ScreenTime.give(minutes: 10, to: child.id, data: &data)
        XCTAssertEqual(ScreenTime.markUsed(minutes: 4, by: child.id, data: &data), 4)
        XCTAssertEqual(ScreenTime.deduct(minutes: 30, from: child.id, note: "Late to bed", data: &data), 6)
        XCTAssertEqual(ScreenTime.available(childID: child.id, data: data), 0)
        XCTAssertEqual(ScreenTime.deduct(minutes: 5, from: child.id, data: &data), 0)
        XCTAssertEqual(ScreenTime.markUsed(minutes: 5, by: child.id, data: &data), 0)
        XCTAssertEqual(data.ledger.count, 3)
        XCTAssertEqual(data.ledger.map(\.kind), [.bonus, .granted, .deducted])
    }

    func testUndoGiftUnlessAlreadyUsed() throws {
        var (data, child) = family()
        let a = try XCTUnwrap(ScreenTime.give(minutes: 15, to: child.id, data: &data))
        XCTAssertEqual(ScreenTime.undo(entryID: a.id, data: &data), .undone)
        XCTAssertEqual(ScreenTime.available(childID: child.id, data: data), 0)
        let b = try XCTUnwrap(ScreenTime.give(minutes: 15, to: child.id, data: &data))
        ScreenTime.markUsed(minutes: 10, by: child.id, data: &data)
        XCTAssertEqual(ScreenTime.undo(entryID: b.id, data: &data), .alreadyUsed(available: 5))
        XCTAssertEqual(ScreenTime.available(childID: child.id, data: data), 5)
        XCTAssertEqual(ScreenTime.undo(entryID: UUID(), data: &data), .notFound)
    }

    func testManualGrantsDoNotTouchStarsXPLevelsTrophiesOrDailyCap() throws {
        var (data, child) = family()
        let before = Progression.stats(for: child, in: data)
        let trophies = data.trophyUnlocks
        ScreenTime.give(minutes: 30, to: child.id, data: &data)
        ScreenTime.give(minutes: 30, to: child.id, data: &data)
        let after = Progression.stats(for: try XCTUnwrap(data.children.first), in: data)
        XCTAssertEqual(after.totalStars, before.totalStars)
        XCTAssertEqual(after.xp, before.xp)
        XCTAssertEqual(data.children.first?.level, child.level)
        XCTAssertEqual(data.trophyUnlocks, trophies)
        XCTAssertEqual(RewardEngine.earnedToday(ledger: data.ledger, childID: child.id).minutes, 0)
        XCTAssertEqual(RewardEngine.balance(ledger: data.ledger, childID: child.id).lifetimeMinutes, 0)
    }

    func testCelebrationShowsOnceAndAddsUp() {
        var (data, child) = family()
        ScreenTime.give(minutes: 15, to: child.id, givenBy: "Mom", data: &data)
        XCTAssertEqual(ScreenTime.celebration(for: ScreenTime.unseenGifts(childID: child.id, data: data)),
                       "Mom gave you 15 minutes of Screen Time!")
        ScreenTime.give(minutes: 60, to: child.id, givenBy: "Mom", data: &data)
        XCTAssertEqual(ScreenTime.celebration(for: ScreenTime.unseenGifts(childID: child.id, data: data)),
                       "Mom gave you 1 hour 15 minutes of Screen Time!")
        ScreenTime.give(minutes: 1, to: child.id, givenBy: "Dad", data: &data)
        XCTAssertTrue(ScreenTime.celebration(for: ScreenTime.unseenGifts(childID: child.id, data: data)).hasPrefix("Your grown-ups gave you"))
        ScreenTime.markGiftsSeen(childID: child.id, data: &data)
        XCTAssertTrue(ScreenTime.unseenGifts(childID: child.id, data: data).isEmpty)
        // Automatic entries never celebrate.
        data.ledger.append(LedgerEntry(childID: child.id, kind: .earned, minutes: 5))
        XCTAssertTrue(ScreenTime.unseenGifts(childID: child.id, data: data).isEmpty)
    }

    func testOldLedgerAndSettingsDecode() throws {
        let json = """
        {"id":"\(UUID().uuidString)","childID":"\(UUID().uuidString)","date":0,"kind":"granted","minutes":-5,"cents":0,"note":"x"}
        """
        let e = try JSONDecoder().decode(LedgerEntry.self, from: Data(json.utf8))
        XCTAssertNil(e.givenBy)
        XCTAssertNil(e.seenByChild)
        let s = try JSONDecoder().decode(AppSettings.self, from: Data("""
        {"storiesToLevelUp":4,"allowTapToAdvance":false,"ai":{"baseURL":"https://x","model":"m","includeFirstName":true}}
        """.utf8))
        XCTAssertNil(s.lastGiver)
        var (data, child) = family()
        ScreenTime.give(minutes: 10, to: child.id, note: "Chores", givenBy: "Dad", data: &data)
        let back = try JSONDecoder().decode(FamilyData.self, from: JSONEncoder().encode(data))
        XCTAssertEqual(back.ledger.first?.givenBy, "Dad")
        XCTAssertEqual(back.ledger.first?.seenByChild, false)
        XCTAssertEqual(back.ledger.first?.kind, .bonus)
    }
}
