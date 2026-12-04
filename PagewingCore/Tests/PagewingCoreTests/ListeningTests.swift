import XCTest
@testable import PagewingCore

final class ListeningTests: XCTestCase {
    // MARK: Normalisation

    func testNormalisationHandlesCasePunctuationNumbersAndContractions() {
        XCTAssertEqual(Tokenizer.normalize("“Look!”"), "look")
        XCTAssertEqual(Tokenizer.normalize("DON'T"), "dont")
        XCTAssertEqual(Tokenizer.normalize("don’t"), "dont")
        XCTAssertEqual(Tokenizer.normalize("3"), "three")
        XCTAssertEqual(Tokenizer.normalize("21"), "twentyone")
        XCTAssertEqual(Tokenizer.normalize("café,"), "cafe")
    }

    func testPhoneticKeysGroupSoundAlikes() {
        XCTAssertEqual(Phonetic.key("phone"), Phonetic.key("fone"))
        XCTAssertEqual(Phonetic.key("night"), Phonetic.key("nite"))
        XCTAssertEqual(Phonetic.key("knee"), Phonetic.key("nee"))
        XCTAssertEqual(Phonetic.key("cat"), Phonetic.key("kat"))
        XCTAssertEqual(Phonetic.key("laugh"), Phonetic.key("laff"))
        XCTAssertNotEqual(Phonetic.key("cat"), Phonetic.key("hat"))
        XCTAssertNotEqual(Phonetic.key("dog"), Phonetic.key("log"))
    }

    // MARK: Matching

    func testHomophonesAndNumbersMatchAtEveryLevel() {
        for l in Leniency.allCases {
            XCTAssertTrue(WordTracker.matches("two", "to", leniency: l))
            XCTAssertTrue(WordTracker.matches("their", "there", leniency: l))
            XCTAssertTrue(WordTracker.matches(Tokenizer.normalize("2"), "too", leniency: l))
            XCTAssertTrue(WordTracker.matches("dogs", "dog", leniency: l))
        }
    }

    func testShortWordsForgivenOnlyWhenLenient() {
        // A recogniser hearing "big" as "bag" or "sat" as "sad".
        XCTAssertFalse(WordTracker.matches("bag", "big", leniency: .strict))
        XCTAssertTrue(WordTracker.matches("bag", "big", leniency: .normal))
        XCTAssertTrue(WordTracker.matches("sad", "sat", leniency: .easy))
        // Different first sound never counts.
        for l in Leniency.allCases { XCTAssertFalse(WordTracker.matches("hat", "cat", leniency: l)) }
        XCTAssertTrue(WordTracker.matches("kat", "cat", leniency: .easy))
    }

    func testLongerWordsGetMoreTolerance() {
        XCTAssertTrue(WordTracker.matches("elefant", "elephant", leniency: .easy))
        XCTAssertTrue(WordTracker.matches("butterfli", "butterfly", leniency: .normal))
        XCTAssertTrue(WordTracker.matches("enormus", "enormous", leniency: .strict))
        XCTAssertFalse(WordTracker.matches("elevator", "elephant", leniency: .easy))
        XCTAssertFalse(WordTracker.matches("castle", "because", leniency: .easy))
    }

    func testSoundAlikeSpellingsCountWhenLenient() {
        XCTAssertTrue(WordTracker.matches("nite", "night", leniency: .normal))
        XCTAssertTrue(WordTracker.matches("laff", "laugh", leniency: .easy))
        XCTAssertFalse(WordTracker.matches("laff", "laugh", leniency: .strict))
    }

    // MARK: Following along

    func testMisheardShortWordNoLongerBlocksTheRestOfThePage() {
        // Before: "rid" for "red" stopped everything after it.
        var strict = WordTracker(page: "The big red ball rolled down the hill.", leniency: .strict)
        strict.update(transcript: "the big rid ball rolled down the hill")
        XCTAssertEqual(strict.cursor, 2)

        var easy = WordTracker(page: "The big red ball rolled down the hill.", leniency: .easy)
        easy.update(transcript: "the big rid ball rolled down the hill")
        XCTAssertTrue(easy.isComplete)

        // Normal: "wed" isn’t close enough, but "ball rolled" heard in a row catches up over "red".
        var normal = WordTracker(page: "The big red ball rolled down the hill.", leniency: .normal)
        normal.update(transcript: "the big wed ball rolled down the hill")
        XCTAssertTrue(normal.isComplete)
        XCTAssertTrue(normal.caughtUp.contains(2))
    }

    func testDroppedSightWordsAreCreditedWhenReaderMovesOn() {
        var t = WordTracker(page: "Sam went to the park with his dog.", leniency: .easy)
        // The recogniser drops "to the".
        t.update(transcript: "sam went park with his dog")
        XCTAssertTrue(t.isComplete)
        XCTAssertEqual(t.caughtUp, [2, 3])
    }

    func testNormalCatchesUpOnlyWithTwoWordsInARow() {
        var t = WordTracker(page: "The turtle swam slowly across the pond.", leniency: .normal)
        t.update(transcript: "the turtle")
        XCTAssertEqual(t.cursor, 2)
        // "swam" garbled, then "slowly" alone: wait (could be a guess)...
        t.update(transcript: "the turtle zzz slowly")
        XCTAssertEqual(t.cursor, 2)
        // ...then "slowly across" in a row: catch up over "swam".
        t.update(transcript: "the turtle zzz slowly across")
        XCTAssertEqual(t.cursor, 5)
    }

    func testRereadingEarlierWordsDoesNotJumpAhead() {
        var t = WordTracker(page: "The cat and the dog ran to the barn.", leniency: .easy)
        t.update(transcript: "the")
        XCTAssertEqual(t.cursor, 1)
        // Stuck on "cat"; the child starts over with "the".
        t.update(transcript: "the the")
        XCTAssertEqual(t.cursor, 1)
    }

    func testStrictNeverSkipsContentWords() {
        var t = WordTracker(page: "The turtle swam slowly across the pond.", leniency: .strict)
        t.update(transcript: "the turtle zzz slowly across the pond")
        XCTAssertEqual(t.cursor, 2)
    }

    func testContractionsReadInFull() {
        var t = WordTracker(page: "I don't like rain.", leniency: .normal)
        t.update(transcript: "i do not like rain")
        XCTAssertTrue(t.isComplete)
        var u = WordTracker(page: "We can not stop.", leniency: .strict)
        u.update(transcript: "we can't stop")
        XCTAssertTrue(u.isComplete)
    }

    func testPartialResultsMoveTheCursorAndRevisionsNeverGoBack() {
        var t = WordTracker(page: "Look at the moon tonight.", leniency: .easy)
        t.update(transcript: "look at")
        XCTAssertEqual(t.cursor, 2)
        t.update(transcript: "look at the moo")
        XCTAssertEqual(t.cursor, 4)
        t.update(transcript: "luke")   // the recogniser revises the partial
        XCTAssertEqual(t.cursor, 4)
    }

    func testRecogniserSegmentsWithSpacesOrDigits() {
        var t = WordTracker(page: "I have three red apples.", leniency: .normal)
        t.update(transcript: ["I have", "3", "red", "apples."])
        XCTAssertTrue(t.isComplete)
    }

    func testIReadItKeepsFollowingTheSameSession() {
        var t = WordTracker(page: "The quokka hopped over the log.", leniency: .strict)
        t.update(transcript: "the kwakka")      // stuck on a tricky word
        XCTAssertEqual(t.cursor, 1)
        t.advanceByTap()                        // "I read it"
        t.update(transcript: "the kwakka hopped over")
        XCTAssertEqual(t.cursor, 4)
    }

    // MARK: Settings

    func testLeniencyDefaultsAndMigration() throws {
        XCTAssertEqual(Leniency.automatic(forLevel: 1), .easy)
        XCTAssertEqual(Leniency.automatic(forLevel: 6), .easy)
        XCTAssertEqual(Leniency.automatic(forLevel: 7), .normal)
        var c = ChildProfile(firstName: "Ava", age: 5)
        XCTAssertNil(c.readingLeniency)
        XCTAssertTrue(c.showIReadIt)
        XCTAssertEqual(c.effectiveLeniency, .automatic(forLevel: c.level))
        c.readingLeniency = .strict
        let data = try JSONEncoder().encode(c)
        let back = try JSONDecoder().decode(ChildProfile.self, from: data)
        XCTAssertEqual(back.readingLeniency, .strict)
        // A profile saved before build 109 decodes with defaults.
        var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        obj.removeValue(forKey: "readingLeniency")
        obj.removeValue(forKey: "showIReadIt")
        let old = try JSONDecoder().decode(ChildProfile.self, from: JSONSerialization.data(withJSONObject: obj))
        XCTAssertNil(old.readingLeniency)
        XCTAssertTrue(old.showIReadIt)
        XCTAssertEqual(Leniency.easy.autoAdvanceSeconds, 6)
        XCTAssertNil(Leniency.strict.autoAdvanceSeconds)
    }
}
