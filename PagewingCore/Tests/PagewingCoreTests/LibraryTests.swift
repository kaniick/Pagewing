import XCTest
import PagewingCore

final class LibraryTests: XCTestCase {
    func testLibraryLoads() throws {
        let stories = try StoryLibrary.loadBundled()
        XCTAssertGreaterThanOrEqual(stories.count, 60)
        XCTAssertEqual(Set(stories.map(\.id)).count, stories.count, "story ids are unique")
        for level in 1...Level.count {
            XCTAssertGreaterThanOrEqual(stories.filter { $0.level == level }.count, 5, "level \(level) has at least 5 stories")
        }
    }

    func testEveryStoryFitsItsLevel() throws {
        for s in try StoryLibrary.loadBundled() {
            let level = Level.number(s.level)
            XCTAssertTrue(level.pageCount.contains(s.pages.count), "\(s.id): \(s.pages.count) pages")
            for (i, page) in s.pages.enumerated() {
                let n = Tokenizer.tokens(in: page).count
                XCTAssertTrue(level.wordsPerPage.contains(n), "\(s.id) page \(i + 1): \(n) words")
            }
            XCTAssertEqual(s.questions.count, level.questionCount, "\(s.id) questions")
            for q in s.questions { XCTAssertTrue(q.isValid, "\(s.id): \(q.prompt)") }
            XCTAssertFalse(s.summary.isEmpty, s.id)
        }
    }

    func testEveryStoryPassesHouseRules() throws {
        for s in try StoryLibrary.loadBundled() {
            XCTAssertEqual(ContentFilter.findings(in: s), [], "\(s.id) breaks a content rule")
        }
    }

    func testTeenLevelsIncludeNonfiction() throws {
        let stories = try StoryLibrary.loadBundled()
        for level in 9...12 {
            XCTAssertGreaterThanOrEqual(stories.filter { $0.level == level && $0.genre == .nonfiction }.count, 2)
        }
    }

    func testFilterMatchesWholeWordsOnly() {
        XCTAssertEqual(ContentFilter.findings(in: "The hamster used a hammer. What a shame."), [])
        XCTAssertEqual(ContentFilter.findings(in: "They ate ham and eggs.").map(\.word), ["ham"])
        XCTAssertEqual(ContentFilter.findings(in: "BACON!").map(\.word), ["bacon"])
        XCTAssertEqual(ContentFilter.findings(in: "a hot dog stand").map(\.word), ["hot dog"])
        XCTAssertEqual(ContentFilter.findings(in: "Marshmallows by the fire").map(\.word), ["marshmallows"])
    }

    func testShelfShowsLevelsUpToChildAndApprovedStoriesOnly() throws {
        let stories = try StoryLibrary.loadBundled()
        let child = ChildProfile(firstName: "Ava", age: 6, level: 3)
        let mine = Story(id: "ai-1", title: "Ava’s Day", level: 3, genre: .fiction, emoji: "⭐️", color: "#000000",
                         summary: "", pages: ["Hi."], questions: [], childID: child.id, approved: true, createdAt: Date())
        let pending = Story(id: "ai-2", title: "Pending", level: 3, genre: .fiction, emoji: "⭐️", color: "#000000",
                            summary: "", pages: ["Hi."], questions: [], childID: child.id, approved: false)
        let shelf = StoryLibrary.shelf(for: child, bundled: stories, generated: [mine, pending])
        XCTAssertEqual(shelf.first?.id, "ai-1")
        XCTAssertFalse(shelf.contains { $0.id == "ai-2" })
        XCTAssertTrue(shelf.allSatisfy { $0.level <= 3 })
        XCTAssertEqual(shelf[1].level, 3, "current level comes first")
    }

    func testSuggestedLevels() {
        XCTAssertEqual(Level.suggested(forAge: 4), 1)
        XCTAssertEqual(Level.suggested(forAge: 8), 6)
        XCTAssertEqual(Level.suggested(forAge: 16), 12)
        XCTAssertEqual(Level.suggested(forAge: 3), 1)
        XCTAssertEqual(Level.suggested(forAge: 18), 12)
        XCTAssertEqual(Level.all.count, 12)
    }
}
