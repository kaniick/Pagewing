import XCTest
import PagewingCore

final class WordTrackerTests: XCTestCase {
    func testTokenizerKeepsPunctuationForDisplay() {
        let t = Tokenizer.tokens(in: "“Come in, Dot,” she said. — Splash!")
        XCTAssertEqual(t.map(\.normalized), ["come", "in", "dot", "she", "said", "splash"])
        XCTAssertEqual(t[2].display, "Dot,”")
        XCTAssertEqual(t[4].display, "said. —")
    }

    func testParagraphs() {
        let t = Tokenizer.tokens(in: "One two.\n\nThree four.")
        XCTAssertEqual(t.map(\.paragraph), [0, 0, 1, 1])
    }

    func testNumbersAndContractions() {
        XCTAssertEqual(Tokenizer.normalize("3"), "three")
        XCTAssertEqual(Tokenizer.normalize("21"), "twentyone")
        XCTAssertEqual(Tokenizer.normalize("1969"), "nineteensixtynine")
        XCTAssertEqual(Tokenizer.normalize("2005"), "twothousandfive")
        XCTAssertEqual(Tokenizer.normalize("Don’t!"), "dont")
        XCTAssertEqual(Tokenizer.normalize("don't"), "dont")
        XCTAssertEqual(Tokenizer.normalize("Café"), "cafe")
    }

    func testReadsInOrder() {
        var w = WordTracker(page: "The big red ball can roll.")
        w.update(transcript: "the big")
        XCTAssertEqual(w.cursor, 2)
        w.update(transcript: "the big red ball can roll")
        XCTAssertTrue(w.isComplete)
    }

    func testCannotSkipAhead() {
        var w = WordTracker(page: "Pip can dig in the mud.")
        w.update(transcript: "mud")
        XCTAssertEqual(w.cursor, 0, "jumping to the last word must not count")
        w.update(transcript: "mud pip can")
        XCTAssertEqual(w.cursor, 2)
    }

    func testShortWordsDoNotFuzzyMatch() {
        var w = WordTracker(page: "The cat sat.")
        w.update(transcript: "the hat")
        XCTAssertEqual(w.cursor, 1, "cat and hat are different words")
    }

    func testForgivesSmallMispronunciation() {
        var w = WordTracker(page: "Penguins huddle together.")
        w.update(transcript: "penguin huddles togeter")
        XCTAssertTrue(w.isComplete)
    }

    func testHomophonesAndNumbers() {
        var w = WordTracker(page: "I see two bears by the sea.")
        w.update(transcript: "eye sea 2 bares buy the see")
        XCTAssertTrue(w.isComplete)
    }

    func testDroppedShortWord() {
        var w = WordTracker(page: "Look at the fish.")
        w.update(transcript: "look at fish")
        XCTAssertTrue(w.isComplete)
    }

    func testSplitAndJoinedCompounds() {
        var w = WordTracker(page: "Everyone saw the sunflower.")
        w.update(transcript: "every one saw the sun flower")
        XCTAssertTrue(w.isComplete)
        var w2 = WordTracker(page: "I can not wait.")
        w2.update(transcript: "I cannot wait")
        XCTAssertTrue(w2.isComplete)
    }

    func testNamesAreLenient() {
        var w = WordTracker(page: "Kaniick ran home.", names: ["Kaniick"])
        w.update(transcript: "kenik ran home")
        XCTAssertTrue(w.isComplete)
    }

    func testHeardWordBecomesLenient() {
        var w = WordTracker(page: "A brachiosaurus walked.")
        w.update(transcript: "a")
        XCTAssertEqual(w.cursor, 1)
        w.markHeard()
        w.beginSession()
        w.update(transcript: "brackyosaurus walked")
        XCTAssertTrue(w.isComplete)
    }

    func testSessionsContinueFromCursor() {
        var w = WordTracker(page: "One two three four.")
        w.update(transcript: "one two")
        w.beginSession()
        w.update(transcript: "three")
        XCTAssertEqual(w.cursor, 3)
    }

    func testRevisedPartialsNeverMoveBack() {
        var w = WordTracker(page: "Sun and fun.")
        w.update(transcript: "sun and")
        w.update(transcript: "son")
        XCTAssertEqual(w.cursor, 2)
    }

    func testTapAdvance() {
        var w = WordTracker(page: "Hi there.")
        w.advanceByTap()
        w.advanceByTap()
        w.advanceByTap()
        XCTAssertTrue(w.isComplete)
        XCTAssertEqual(w.cursor, 2)
    }
}
