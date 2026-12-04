import XCTest
@testable import PagewingCore

final class SpellingTests: XCTestCase {
    func testTheBlanksTheH() {
        let p = Spelling.puzzle(word: "the", level: 1, spellSuccesses: 0, maxBlanks: 3, seed: 1)
        XCTAssertEqual(p.masked, "t _ e")
        XCTAssertEqual(p.answer, ["h"])
        XCTAssertTrue(p.tiles.contains("h"))
        XCTAssertTrue(p.fits("h", slot: 0))
        XCTAssertFalse(p.fits("n", slot: 0))
        XCTAssertGreaterThanOrEqual(p.tiles.count, 3, "correct letter plus distractors")
        XCTAssertEqual(Set(p.tiles).count, p.tiles.count, "no duplicate tiles")
    }

    func testTrickyPartsComeFirst() {
        XCTAssertEqual(Spelling.puzzle(word: "knee", level: 2, spellSuccesses: 0, maxBlanks: 3).blanks.first, 0, "silent k")
        let write = Spelling.puzzle(word: "write", level: 2, spellSuccesses: 0, maxBlanks: 1)
        XCTAssertTrue([0, 4].contains(write.blanks[0]), "silent w or magic e, got \(write.masked)")
        let rain = Spelling.puzzle(word: "rain", level: 3, spellSuccesses: 0, maxBlanks: 3)
        XCTAssertTrue(rain.blanks.allSatisfy { [1, 2].contains($0) }, "vowel team ai, got \(rain.masked)")
        let cake = Spelling.puzzle(word: "cake", level: 1, spellSuccesses: 0, maxBlanks: 3)
        XCTAssertEqual(cake.masked, "c a k _", "magic e")
        let ship = Spelling.puzzle(word: "ship", level: 1, spellSuccesses: 0, maxBlanks: 3)
        XCTAssertEqual(ship.masked, "s _ i p", "digraph sh")
        XCTAssertFalse(Spelling.puzzle(word: "dog", level: 1, spellSuccesses: 0, maxBlanks: 3).blanks.contains(0), "first letter is kept as an anchor")
    }

    func testDifficultyScalesTowardFullSpelling() {
        XCTAssertEqual(Spelling.blankCount(letterCount: 3, level: 1, spellSuccesses: 0, maxBlanks: 3), 1)
        XCTAssertEqual(Spelling.blankCount(letterCount: 3, level: 1, spellSuccesses: 1, maxBlanks: 3), 2)
        XCTAssertEqual(Spelling.blankCount(letterCount: 3, level: 1, spellSuccesses: 2, maxBlanks: 3), 3)
        XCTAssertTrue(Spelling.puzzle(word: "the", level: 1, spellSuccesses: 2, maxBlanks: 3).isFullSpelling)
        XCTAssertEqual(Spelling.blankCount(letterCount: 8, level: 2, spellSuccesses: 0, maxBlanks: 10), 2)
        XCTAssertEqual(Spelling.blankCount(letterCount: 8, level: 9, spellSuccesses: 0, maxBlanks: 10), 3, "older readers get more blanks")
        XCTAssertEqual(Spelling.blankCount(letterCount: 12, level: 12, spellSuccesses: 2, maxBlanks: 3), 3, "parent cap")
        XCTAssertEqual(Spelling.blankCount(letterCount: 5, level: 1, spellSuccesses: 0, maxBlanks: 0), 1, "at least one blank")
    }

    func testApostrophesStayFixedAndPuzzlesAreStable() {
        let p = Spelling.puzzle(word: "Don't", level: 5, spellSuccesses: 2, maxBlanks: 10, seed: 3)
        XCTAssertFalse(p.blanks.contains(3), "apostrophe is never a blank")
        XCTAssertEqual(p.letters, Array("don't"))
        XCTAssertEqual(p, Spelling.puzzle(word: "Don't", level: 5, spellSuccesses: 2, maxBlanks: 10, seed: 3))
    }

    func family() -> (FamilyData, UUID) {
        let child = ChildProfile(firstName: "Mo", age: 5)
        return (FamilyData(children: [child]), child.id)
    }

    func testMasteryNeedsSayAndSpellInThreeSessions() {
        var (data, id) = family()
        XCTAssertTrue(data.children[0].spellingEnabled)
        XCTAssertEqual(data.children[0].maxSpellingBlanks, 3)
        Practice.add("the", childID: id, data: &data)
        let w = data.practice[0].id
        let sessions = [UUID(), UUID(), UUID()]
        for s in sessions { Practice.success(wordID: w, session: s, data: &data) }
        XCTAssertFalse(data.practice[0].isMastered, "saying alone isn't enough when spelling is on")
        XCTAssertEqual(data.practice[0].saySuccesses, 3)
        XCTAssertEqual(Practice.spelled(wordID: w, session: sessions[0], data: &data), .counted(1))
        XCTAssertEqual(Practice.spelled(wordID: w, session: sessions[0], data: &data), .alreadyCountedThisSession)
        XCTAssertEqual(Practice.spelled(wordID: w, session: sessions[1], data: &data), .counted(2))
        XCTAssertEqual(data.practice[0].spellSuccesses, 2)
        XCTAssertEqual(Practice.spelled(wordID: w, session: sessions[2], data: &data), .mastered)
        XCTAssertTrue(data.practice[0].isMastered)
        XCTAssertEqual(Progression.stats(for: data.children[0], in: data).totalStars, Practice.masteryStars)
    }

    func testSpellingOffKeepsSayOnlyMastery() {
        var (data, id) = family()
        data.children[0].spellingEnabled = false
        Practice.add("said", childID: id, data: &data)
        for _ in 0..<3 { Practice.success(wordID: data.practice[0].id, session: UUID(), data: &data) }
        XCTAssertTrue(data.practice[0].isMastered)
    }

    func testBuild105PracticeDataMigrates() throws {
        let child = UUID(), w1 = UUID(), w2 = UUID()
        let json = """
        {"schemaVersion":2,"children":[{"id":"\(child.uuidString)","firstName":"Ana","age":6,"level":3}],
         "records":[],"ledger":[],"generatedStories":[],"starSpends":[],"wallets":[],"trophyUnlocks":[],
         "practice":[
          {"id":"\(w1.uuidString)","childID":"\(child.uuidString)","word":"giant","display":"giant","sentence":"",
           "skipCount":2,"firstSkipped":"2026-12-01T10:00:00Z","lastSkipped":"2026-12-02T10:00:00Z",
           "successSessions":["\(UUID().uuidString)","\(UUID().uuidString)","\(UUID().uuidString)"],
           "successDates":[],"masteredAt":"2026-12-03T10:00:00Z","addedByParent":false},
          {"id":"\(w2.uuidString)","childID":"\(child.uuidString)","word":"through","display":"through","sentence":"x",
           "skipCount":1,"firstSkipped":"2026-12-01T10:00:00Z","lastSkipped":"2026-12-01T10:00:00Z",
           "successSessions":["\(UUID().uuidString)"],"successDates":[],"addedByParent":false}]}
        """
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let data = try dec.decode(FamilyData.self, from: Data(json.utf8))
        XCTAssertTrue(data.children[0].spellingEnabled)
        XCTAssertEqual(data.children[0].maxSpellingBlanks, 3)
        let giant = try XCTUnwrap(data.practice.first { $0.id == w1 })
        XCTAssertTrue(giant.isMastered, "say-only mastery from build 105 is kept")
        XCTAssertEqual(giant.spellSuccesses, 0)
        let through = try XCTUnwrap(data.practice.first { $0.id == w2 })
        XCTAssertEqual(through.saySuccesses, 1)
        XCTAssertEqual(through.spellSuccesses, 0)
        XCTAssertFalse(through.isMastered)
    }
}
