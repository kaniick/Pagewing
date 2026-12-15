import SwiftUI
import UIKit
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
        for name in ["Lexend-Regular.ttf", "Lexend-Medium.ttf", "Lexend-SemiBold.ttf", "Lexend-Bold.ttf",
                     "OpenDyslexic-Regular.otf", "OpenDyslexic-Bold.otf"] {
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

    @MainActor
    func testDesignFontsRegister() {
        FontRegistry.registerBundledFonts()
        for name in ["Lexend-Regular", "Lexend-Medium", "Lexend-SemiBold", "Lexend-Bold", "OpenDyslexic-Regular"] {
            XCTAssertNotNil(UIFont(name: name, size: 17), name)
        }
    }

    /// WCAG contrast: body text at least 7:1, buttons, chips and highlighted words at least 4.5:1, in every theme.
    func testThemesMeetContrast() {
        XCTAssertEqual(ThemeID.allCases.count, 6)
        for id in ThemeID.allCases {
            let t = PWTheme.named(id)
            XCTAssertEqual(t.id, id)
            XCTAssertGreaterThanOrEqual(contrast(t.ink, t.surface), 7, "\(id) ink")
            XCTAssertGreaterThanOrEqual(contrast(t.onPrimary, t.primary), 4.5, "\(id) button")
            XCTAssertGreaterThanOrEqual(contrast(t.tintInk, t.tint), 4.5, "\(id) chip")
            XCTAssertGreaterThanOrEqual(contrast(t.readInk, t.readFill), 4.5, "\(id) read words")
            XCTAssertGreaterThanOrEqual(contrast(t.skipInk, t.skipFill), 4.5, "\(id) skipped words")
            XCTAssertGreaterThanOrEqual(contrast(t.skipInk, t.surface), 4.5, "\(id) skipped outline and icon on the page")
            XCTAssertGreaterThanOrEqual(contrast(t.accentInk, t.accentSoft), 4.5, "\(id) badge")
            XCTAssertGreaterThanOrEqual(contrast(t.inkSoft, t.surface), 4.5, "\(id) secondary text")
            // Spelling step: fixed letters on tint, letter tiles on surface, hinted tile on accentSoft, slot borders.
            XCTAssertGreaterThanOrEqual(contrast(t.ink, t.tint), 4.5, "\(id) spelling fixed letters")
            XCTAssertGreaterThanOrEqual(contrast(t.ink, t.accentSoft), 4.5, "\(id) hinted tile")
            XCTAssertGreaterThanOrEqual(contrast(t.success, t.surface), 3, "\(id) spelled slot border")
            XCTAssertGreaterThanOrEqual(contrast(t.primary, t.surface), 3, "\(id) next blank border")
        }
        XCTAssertTrue(PWTheme.night.isDark)
    }

    @MainActor
    func testDemoFamilyIsSeededOffTheRealStore() throws {
        let model = DemoMode.makeModel()
        XCTAssertEqual(model.children.count, 2)
        let ava = try XCTUnwrap(model.children.first)
        XCTAssertEqual(ava.level, 3)
        XCTAssertGreaterThan(model.stats(for: ava).xp, 0)
        XCTAssertNotNil(DemoMode.readerStory(in: model))
        XCTAssertNotNil(model.nextStory(after: try XCTUnwrap(DemoMode.readerStory(in: model)), for: ava))
    }

    @MainActor
    func testModelSkipsAndPracticePersist() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("family.json")
        let model = AppModel(store: FamilyStore(url: url))
        let child = ChildProfile(firstName: "Ada", age: 7)
        model.upsert(child)
        let stories = model.shelf(for: child).prefix(6)
        for s in stories {
            _ = model.finish(story: s, childID: child.id, questionCount: s.questions.count, firstTryCorrect: s.questions.count,
                             hearWordCount: 0, durationSeconds: 60)
        }
        let c = try XCTUnwrap(model.child(child.id))
        let before = model.stats(for: c).totalStars
        XCTAssertGreaterThanOrEqual(before, 15)
        var free = 0
        XCTAssertTrue(model.useSkip(childID: child.id, freeUsed: &free))
        XCTAssertTrue(model.useSkip(childID: child.id, freeUsed: &free))
        XCTAssertFalse(model.useSkip(childID: child.id, freeUsed: &free))
        XCTAssertEqual(model.skipBudget(childID: child.id, freeUsed: free).total, 0)
        XCTAssertEqual(model.buySkips(childID: child.id), .bought(skips: 3))
        XCTAssertEqual(model.skipBudget(childID: child.id, freeUsed: free).total, 3)
        XCTAssertEqual(model.stats(for: c).totalStars, before - 15)
        let story = try XCTUnwrap(stories.first)
        let tokens = Tokenizer.tokens(in: story.pages[0])
        model.recordSkips([SkippedWord(tokens: tokens, index: 0)], story: story, childID: child.id)
        let reloaded = AppModel(store: FamilyStore(url: url))
        XCTAssertEqual(reloaded.wallet(for: child.id).bankedSkips, 3)
        XCTAssertEqual(reloaded.practiceList(for: child.id).count, 1)
        XCTAssertEqual(reloaded.practiceList(for: child.id).first?.storyID, story.id)
        XCTAssertEqual(reloaded.stats(for: try XCTUnwrap(reloaded.child(child.id))).totalStars, before - 15)
    }

    @MainActor
    func testSpellingSettingsAndProgressPersist() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("family.json")
        let model = AppModel(store: FamilyStore(url: url))
        let child = ChildProfile(firstName: "Ada", age: 7)
        model.upsert(child)
        XCTAssertEqual(model.child(child.id)?.spellingEnabled, true)
        XCTAssertEqual(model.child(child.id)?.maxSpellingBlanks, 3)
        model.setSpelling(maxBlanks: 99, for: child.id)
        XCTAssertEqual(model.child(child.id)?.maxSpellingBlanks, 10)
        model.setSpelling(maxBlanks: 2, for: child.id)
        XCTAssertTrue(model.addPracticeWord("the", childID: child.id))
        let word = try XCTUnwrap(model.practiceList(for: child.id).first)
        XCTAssertEqual(model.practiceSuccess(wordID: word.id, session: UUID()), .counted(1))
        XCTAssertEqual(model.practiceSpelled(wordID: word.id, session: UUID()), .counted(1))
        model.setSpelling(enabled: false, for: child.id)
        let reloaded = AppModel(store: FamilyStore(url: url))
        XCTAssertEqual(reloaded.child(child.id)?.spellingEnabled, false)
        XCTAssertEqual(reloaded.child(child.id)?.maxSpellingBlanks, 2)
        let w = try XCTUnwrap(reloaded.practiceList(for: child.id).first)
        XCTAssertEqual(w.saySuccesses, 1)
        XCTAssertEqual(w.spellSuccesses, 1)
    }

    @MainActor
    func testScreenTimeGiveUndoAndUsePersist() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("family.json")
        let model = AppModel(store: FamilyStore(url: url))
        let child = ChildProfile(firstName: "Ada", age: 7)
        model.upsert(child)
        let xp = model.stats(for: child).xp
        let gift = try XCTUnwrap(model.giveScreenTime(minutes: 15, to: child.id, note: "Chores", givenBy: "Dad"))
        XCTAssertEqual(model.balance(for: child.id).minutes, 15)
        XCTAssertEqual(model.lastGiver, "Dad")
        XCTAssertEqual(model.unseenGifts(for: child.id).count, 1)
        XCTAssertEqual(model.markScreenTimeUsed(minutes: 20, by: child.id), 15)
        XCTAssertEqual(model.undoScreenTimeGift(gift.id), .alreadyUsed(available: 0))
        model.giveScreenTime(minutes: 10, to: child.id, givenBy: "Mom")
        XCTAssertEqual(model.deductScreenTime(minutes: 4, from: child.id), 4)
        model.markGiftsSeen(for: child.id)
        let reloaded = AppModel(store: FamilyStore(url: url))
        XCTAssertEqual(reloaded.balance(for: child.id).minutes, 6)
        XCTAssertTrue(reloaded.unseenGifts(for: child.id).isEmpty)
        XCTAssertEqual(reloaded.ledger(for: child.id).filter { $0.kind == .bonus }.map(\.givenBy), ["Mom", "Dad"])
        // Same-second entries: newest added first, and the order survives saving and loading.
        for _ in 0..<5 {
            XCTAssertEqual(reloaded.ledger(for: child.id).filter { $0.kind == .bonus }.map(\.givenBy), ["Mom", "Dad"])
        }
        XCTAssertEqual(reloaded.stats(for: try XCTUnwrap(reloaded.child(child.id))).xp, xp)
        XCTAssertEqual(LedgerText.kind(try XCTUnwrap(reloaded.ledger(for: child.id).first { $0.kind == .bonus })), "Given by Mom")
    }

    @MainActor
    func testListeningSettingsPersist() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("family.json")
        let model = AppModel(store: FamilyStore(url: url))
        let child = ChildProfile(firstName: "Ada", age: 5)
        model.upsert(child)
        XCTAssertNil(model.child(child.id)?.readingLeniency)
        XCTAssertEqual(model.child(child.id)?.effectiveLeniency, .easy)
        XCTAssertEqual(model.child(child.id)?.showIReadIt, true)
        model.setListening(leniency: .some(.strict), showIReadIt: false, for: child.id)
        let reloaded = AppModel(store: FamilyStore(url: url))
        XCTAssertEqual(reloaded.child(child.id)?.readingLeniency, .strict)
        XCTAssertEqual(reloaded.child(child.id)?.showIReadIt, false)
        reloaded.setListening(leniency: .some(nil), for: child.id)
        XCTAssertNil(reloaded.child(child.id)?.readingLeniency)
    }

    @MainActor
    func testReaderFollowsAlongForgivinglyAtEasy() {
        // The read-along at Easy: a misheard short word doesn't stop the page.
        var t = WordTracker(page: "The big red ball rolled away.", leniency: .easy)
        t.update(transcript: ["The", "big", "rid", "ball", "rolled", "away"])
        XCTAssertTrue(t.isComplete)
    }

    @MainActor
    func testDemoSpellWordIsReady() throws {
        let model = DemoMode.makeModel()
        let ava = try XCTUnwrap(model.children.first)
        let the = try XCTUnwrap(model.practiceList(for: ava.id).first { $0.word == "the" })
        let p = Spelling.puzzle(word: the.display, level: ava.level, spellSuccesses: the.spellSuccesses, maxBlanks: ava.maxSpellingBlanks, seed: 7)
        XCTAssertEqual(p.masked, "t _ e")
        XCTAssertNotNil(model.practiceList(for: ava.id).first { $0.word == "giant" }?.masteredAt)
    }

    private func contrast(_ a: Color, _ b: Color) -> Double {
        func lum(_ c: Color) -> Double {
            let r = c.resolve(in: EnvironmentValues())
            return 0.2126 * Double(r.linearRed) + 0.7152 * Double(r.linearGreen) + 0.0722 * Double(r.linearBlue)
        }
        let x = lum(a), y = lum(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    // MARK: Story illustrations

    func testEveryBundledPageImageDecodes() throws {
        for story in StoryLibrary.bundled {
            for i in story.pages.indices {
                XCTAssertNotNil(StoryArtImages.image(storyID: story.id, pageIndex: i), "\(story.id) page \(i + 1)")
            }
        }
    }

    @MainActor
    func testReduceMotionRendersStillPicture() throws {
        let story = try XCTUnwrap(StoryLibrary.bundled.first)
        let still = StoryArtView(storyID: story.id, pageIndex: 0, forceReduceMotion: true)
        XCTAssertTrue(still.reduceMotion)
        let renderer = ImageRenderer(content: still.frame(width: 400, height: 300))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.uiImage, "still picture renders without a timeline")
        XCTAssertEqual(image.size.width, 400, accuracy: 1)
        let art = StoryArt.art(storyID: story.id, pageIndex: 0)
        XCTAssertEqual(KenBurns.camera(for: art, at: 5, reduceMotion: true), .identity)
    }

    func testCoverFallsBackToEmojiWithoutArt() {
        XCTAssertFalse(StoryArtImages.hasArt(storyID: "made-for-you-123"))
        XCTAssertNil(StoryArtImages.image(storyID: "made-for-you-123", pageIndex: 0))
    }
}
