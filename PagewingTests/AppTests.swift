import XCTest
import PagewingCore
@testable import Pagewing

final class AppTests: XCTestCase {
    func testPinHashIsSaltedAndStable() {
        let a = ParentPIN.hash("1234", salt: "salt-a")
        XCTAssertEqual(a, ParentPIN.hash("1234", salt: "salt-a"))
        XCTAssertNotEqual(a, ParentPIN.hash("1234", salt: "salt-b"))
        XCTAssertNotEqual(a, ParentPIN.hash("4321", salt: "salt-a"))
        XCTAssertEqual(a.count, 64)
    }

    func testPinRules() {
        XCTAssertTrue(ParentPIN.isAcceptable("2580"))
        XCTAssertFalse(ParentPIN.isAcceptable("12"))
        XCTAssertFalse(ParentPIN.isAcceptable("12a4"))
    }

    func testHexColors() {
        let c = HexColor.rgb("#FF8000")
        XCTAssertEqual(c.r, 1, accuracy: 0.001)
        XCTAssertEqual(c.g, 128.0 / 255, accuracy: 0.001)
        XCTAssertEqual(c.b, 0, accuracy: 0.001)
        XCTAssertEqual(HexColor.rgb("nope").r, 0.36, accuracy: 0.001)
    }

    func testReadingSizeShrinksWithLevel() {
        let young = Theme.readingSize(level: 1, scale: 1, wide: false)
        let teen = Theme.readingSize(level: 12, scale: 1, wide: false)
        XCTAssertGreaterThan(young, teen)
        XCTAssertGreaterThan(Theme.readingSize(level: 5, scale: 1, wide: true), Theme.readingSize(level: 5, scale: 1, wide: false))
    }

    func testBundledFontsShip() {
        for name in ["Lexend.ttf", "OpenDyslexic-Regular.otf", "OpenDyslexic-Bold.otf"] {
            let parts = name.split(separator: ".").map(String.init)
            XCTAssertNotNil(Bundle.main.url(forResource: parts[0], withExtension: parts[1]), name)
        }
    }

    func testStoryLibraryIsInTheAppBundle() {
        XCTAssertGreaterThanOrEqual(StoryLibrary.bundled.count, 60)
    }

    @MainActor
    func testModelFinishesAStoryAndTracksRewards() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("family.json")
        let model = AppModel(store: FamilyStore(url: url))
        let child = ChildProfile(firstName: "Ada", age: 7, rewards: RewardSettings(screenTimeEnabled: true, moneyEnabled: true))
        model.upsert(child)
        let story = try XCTUnwrap(model.shelf(for: child).first)
        let result = try XCTUnwrap(model.finish(story: story, childID: child.id, questionCount: story.questions.count,
                                                firstTryCorrect: story.questions.count, hearWordCount: 0, durationSeconds: 90))
        XCTAssertEqual(result.record.stars, 3)
        let owed = model.balance(for: child.id)
        XCTAssertGreaterThan(owed.minutes, 0)
        model.grant(minutes: owed.minutes, to: child.id)
        model.pay(cents: owed.cents, to: child.id)
        XCTAssertEqual(model.balance(for: child.id).minutes, 0)
        XCTAssertEqual(model.balance(for: child.id).cents, 0)

        let reloaded = AppModel(store: FamilyStore(url: url))
        XCTAssertEqual(reloaded.records(for: child.id).count, 1)
    }
}
