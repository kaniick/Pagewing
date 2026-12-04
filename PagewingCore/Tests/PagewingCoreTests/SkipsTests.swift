import XCTest
import PagewingCore

final class SkipsTests: XCTestCase {
    func story(_ id: String, level: Int = 2) -> Story {
        Story(id: id, title: "Story \(id)", level: level, genre: .fiction, emoji: "📖", color: "#000000", summary: "",
              pages: ["one two three four five"], questions: [Question(prompt: "q", choices: ["a", "b"], answer: 0)])
    }

    /// A child at level 2 who has finished `stories` three-star stories (3 stars each).
    func family(stories: Int, needed: Int = 10, rewards: RewardSettings = RewardSettings()) -> (FamilyData, UUID) {
        let child = ChildProfile(firstName: "Mo", age: 5, level: 2, rewards: rewards)
        var data = FamilyData(children: [child], settings: AppSettings(storiesToLevelUp: needed))
        for i in 0..<stories {
            _ = Completion.finish(story: story("s\(i)"), childID: child.id, data: &data, questionCount: 1, firstTryCorrect: 1,
                                  hearWordCount: 0, durationSeconds: 30)
        }
        return (data, child.id)
    }

    func stars(_ data: FamilyData, _ id: UUID) -> Int {
        Progression.stats(for: data.children.first { $0.id == id }!, in: data).totalStars
    }

    func testDefaults() {
        let r = RewardSettings()
        XCTAssertEqual(r.freeSkipsPerStory, 2)
        XCTAssertTrue(r.allowBuyingSkips)
        XCTAssertEqual(r.skipPackStars, 15)
        XCTAssertEqual(r.skipPackSize, 3)
    }

    func testFreeSkipsThenBankedThenNone() {
        var (data, id) = family(stories: 5)  // 15 stars
        var freeUsed = 0
        XCTAssertEqual(Skips.budget(settings: data.children[0].rewards, freeUsedThisStory: 0, banked: 0).total, 2)
        XCTAssertTrue(Skips.use(childID: id, freeUsed: &freeUsed, data: &data))
        XCTAssertTrue(Skips.use(childID: id, freeUsed: &freeUsed, data: &data))
        XCTAssertEqual(freeUsed, 2)
        XCTAssertFalse(Skips.use(childID: id, freeUsed: &freeUsed, data: &data), "no free or banked skips left")

        XCTAssertEqual(Skips.buy(childID: id, data: &data), .bought(skips: 3))
        XCTAssertEqual(data.wallet(for: id).bankedSkips, 3)
        XCTAssertTrue(Skips.use(childID: id, freeUsed: &freeUsed, data: &data))
        XCTAssertEqual(data.wallet(for: id).bankedSkips, 2, "banked skips are used after the free ones")

        // A new story resets free skips; banked ones carry over.
        var nextStory = 0
        let b = Skips.budget(settings: data.children[0].rewards, freeUsedThisStory: nextStory, banked: data.wallet(for: id).bankedSkips)
        XCTAssertEqual(b.freeLeft, 2)
        XCTAssertEqual(b.banked, 2)
        XCTAssertTrue(Skips.use(childID: id, freeUsed: &nextStory, data: &data))
        XCTAssertEqual(data.wallet(for: id).bankedSkips, 2, "free skip used first")
    }

    func testZeroFreeSkips() {
        var (data, id) = family(stories: 0, rewards: RewardSettings(freeSkipsPerStory: 0))
        var used = 0
        XCTAssertFalse(Skips.use(childID: id, freeUsed: &used, data: &data))
    }

    func testBuyingSpendsTheSingleStarBalance() {
        var (data, id) = family(stories: 6)  // 18 stars
        XCTAssertEqual(stars(data, id), 18)
        XCTAssertEqual(Skips.buy(childID: id, data: &data), .bought(skips: 3))
        XCTAssertEqual(stars(data, id), 3)
        let s = Progression.stats(for: data.children[0], in: data)
        XCTAssertEqual(s.starsEarned, 18)
        XCTAssertEqual(s.starsSpent, 15)
        XCTAssertEqual(Skips.buy(childID: id, data: &data), .notEnoughStars(need: 15, have: 3))
        XCTAssertEqual(data.starSpends.count, 1)
        XCTAssertEqual(data.starSpends[0].level, 2)
    }

    func testBuyingRespectsParentSettings() {
        var (data, id) = family(stories: 10, rewards: RewardSettings(allowBuyingSkips: false))
        XCTAssertEqual(Skips.buy(childID: id, data: &data), .notAllowed)
        data.children[0].rewards.allowBuyingSkips = true
        data.children[0].rewards.skipPackStars = 20
        data.children[0].rewards.skipPackSize = 5
        XCTAssertEqual(Skips.buy(childID: id, data: &data), .bought(skips: 5))
        XCTAssertEqual(stars(data, id), 10)
        XCTAssertEqual(data.wallet(for: id).bankedSkips, 5)
    }

    func testSpendingKeepsUnlockedStarTrophiesButResetsProgress() {
        var (data, id) = family(stories: 9)  // 27 stars → Star Gazer (25)
        XCTAssertTrue(Progression.trophies(for: data.children[0], in: data).contains("stars-25"))
        Skips.buy(childID: id, data: &data)
        XCTAssertEqual(stars(data, id), 12)
        let s = Progression.stats(for: data.children[0], in: data)
        XCTAssertFalse(Trophy.all.first { $0.id == "stars-25" }!.isEarned(s), "balance is below the target now")
        XCTAssertTrue(Progression.trophies(for: data.children[0], in: data).contains("stars-25"), "but the trophy is never revoked")
        // Progress to the next star trophy uses the balance.
        XCTAssertLessThan(s.totalStars, 100)
    }

    func testSpendingSetsLevelProgressBack() {
        // Needs 6 stories and 12 level stars. 5 three-star stories = 15 stars at level 2.
        var (data, id) = family(stories: 5, needed: 6)
        XCTAssertEqual(Progression.levelProgress(child: data.children[0], data: data).stars, 12)
        Skips.buy(childID: id, data: &data)  // 15 spent at level 2 → 0 level stars
        let p = Progression.levelProgress(child: data.children[0], data: data)
        XCTAssertEqual(p.stars, 0)
        XCTAssertEqual(p.starsNeeded, 12)
        XCTAssertEqual(p.stories, 5)
        // Sixth story meets the story count but not the star count, so no level up yet.
        let r = Completion.finish(story: story("s6"), childID: id, data: &data, questionCount: 1, firstTryCorrect: 1,
                                  hearWordCount: 0, durationSeconds: 30)!
        XCTAssertNil(r.leveledUpTo)
        XCTAssertEqual(data.children[0].level, 2)
        for i in 7...9 {
            _ = Completion.finish(story: story("s\(i)"), childID: id, data: &data, questionCount: 1, firstTryCorrect: 1,
                                  hearWordCount: 0, durationSeconds: 30)
        }
        XCTAssertEqual(data.children[0].level, 3, "12 stars earned back at the level")
    }

    func testNoSpendingLevelsUpAsBefore() {
        let (data, _) = family(stories: 3, needed: 3)
        XCTAssertEqual(data.children[0].level, 3)
    }

    func testSentenceAroundSkippedWord() {
        let tokens = Tokenizer.tokens(in: "Max ran home. The enormous dog barked! Then it slept.")
        let i = tokens.firstIndex { $0.normalized == "enormous" }!
        let w = SkippedWord(tokens: tokens, index: i)
        XCTAssertEqual(w.word, "enormous")
        XCTAssertEqual(w.sentence, "The enormous dog barked!")
        let q = Tokenizer.tokens(in: "“Wow,” said Ana.")
        XCTAssertEqual(SkippedWord(tokens: q, index: 0).display, "Wow")
    }

    func testPracticeListMergesRepeats() {
        var (data, id) = family(stories: 0)
        let a = SkippedWord(display: "enormous", word: "enormous", sentence: "The enormous dog.")
        Practice.record([a], story: story("x"), childID: id, data: &data)
        Practice.record([a, SkippedWord(display: "Castle", word: "castle", sentence: "A castle.")], story: story("y"), childID: id, data: &data)
        let list = Practice.list(for: id, data: data)
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(list[0].word, "enormous")
        XCTAssertEqual(list[0].skipCount, 2)
        XCTAssertEqual(list[0].storyID, "y")
        XCTAssertTrue(Practice.add("Rhythm!", childID: id, data: &data))
        XCTAssertFalse(Practice.add("rhythm", childID: id, data: &data), "duplicates are ignored")
        XCTAssertFalse(Practice.add("  ", childID: id, data: &data))
        XCTAssertEqual(data.practice.last?.display, "Rhythm")
        XCTAssertTrue(data.practice.last!.addedByParent)
    }

    func testMasteryNeedsThreeSeparateSessions() {
        var (data, id) = family(stories: 0)
        data.children[0].spellingEnabled = false  // say-only mastery
        Practice.record([SkippedWord(display: "giant", word: "giant", sentence: "")], story: nil, childID: id, data: &data)
        let wordID = data.practice[0].id
        let s1 = UUID(), s2 = UUID(), s3 = UUID()
        let xpBefore = Progression.stats(for: data.children[0], in: data).xp
        XCTAssertEqual(Practice.success(wordID: wordID, session: s1, data: &data), .counted(1))
        XCTAssertEqual(Practice.success(wordID: wordID, session: s1, data: &data), .alreadyCountedThisSession)
        XCTAssertEqual(Practice.success(wordID: wordID, session: s2, data: &data), .counted(2))
        XCTAssertFalse(data.practice[0].isMastered)
        XCTAssertEqual(Practice.success(wordID: wordID, session: s3, data: &data), .mastered)
        XCTAssertTrue(data.practice[0].isMastered)
        let s = Progression.stats(for: data.children[0], in: data)
        XCTAssertEqual(s.xp, xpBefore + Practice.masteryXP)
        XCTAssertEqual(s.totalStars, Practice.masteryStars)
        XCTAssertEqual(s.wordsMastered, 1)
        // Skipping it again puts it back into practice.
        Practice.record([SkippedWord(display: "giant", word: "giant", sentence: "")], story: nil, childID: id, data: &data)
        XCTAssertFalse(data.practice[0].isMastered)
        XCTAssertEqual(data.practice[0].successes, 0)
    }

    func testVersion1FileMigrates() throws {
        // A build 104 family file: no skip settings, wallets, practice list or trophy unlocks.
        let childID = UUID()
        let records = (0..<9).map { i in
            """
            {"id":"\(UUID().uuidString)","childID":"\(childID.uuidString)","storyID":"s\(i)","storyTitle":"T","level":2,
             "genre":"fiction","generated":false,"date":"2026-12-0\(i % 3 + 1)T10:00:00Z","wordsRead":40,"questionCount":2,
             "firstTryCorrect":2,"hearWordCount":0,"durationSeconds":60,"stars":3,"xp":125,"minutesEarned":6,"centsEarned":0}
            """
        }.joined(separator: ",")
        let json = """
        {"schemaVersion":1,"children":[{"id":"\(childID.uuidString)","firstName":"Ana","age":6,"level":2,"levelLocked":false,
          "avatar":"🦉","interests":[],"font":"lexend","textScale":1,"createdAt":"2026-12-01T10:00:00Z",
          "theme":"night","ring":"plain","backdrop":"cream",
          "rewards":{"screenTimeEnabled":true,"moneyEnabled":false,"minutesPerLevel":[5,6],"centsPerLevel":[10,15],
                     "firstTryBonusPercent":50,"dailyMaxMinutes":60,"dailyMaxCents":300,"rewardRereads":false,"currencyCode":"USD"}}],
         "records":[\(records)],"ledger":[],"generatedStories":[],
         "settings":{"storiesToLevelUp":4,"allowTapToAdvance":false,"ai":{"baseURL":"https://api.openai.com/v1","model":"m","includeFirstName":true}}}
        """
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("family.json")
        try Data(json.utf8).write(to: url)
        let store = FamilyStore(url: url)
        var data = store.load()
        XCTAssertEqual(data.children.count, 1, "old file must load, not fall back to an empty family")
        XCTAssertEqual(data.schemaVersion, FamilyData.currentSchema)
        XCTAssertEqual(data.children[0].theme, .night)
        XCTAssertEqual(data.children[0].rewards.freeSkipsPerStory, 2)
        XCTAssertEqual(data.children[0].rewards.skipPackStars, 15)
        XCTAssertTrue(data.practice.isEmpty)
        XCTAssertEqual(data.wallet(for: childID).bankedSkips, 0)
        XCTAssertEqual(Progression.stats(for: data.children[0], in: data).totalStars, 27)
        // Trophies they already had are recorded, so spending can't take them away.
        XCTAssertTrue(data.trophyUnlocks.contains { $0.trophyID == "first-story" })
        XCTAssertTrue(data.trophyUnlocks.contains { $0.trophyID == "stars-25" })
        Skips.buy(childID: childID, data: &data)
        try store.save(data)
        let again = store.load()
        XCTAssertEqual(again.starSpends.count, 1)
        XCTAssertEqual(again.wallet(for: childID).bankedSkips, 3)
        XCTAssertEqual(Progression.stats(for: again.children[0], in: again).totalStars, 12)
        XCTAssertTrue(Progression.trophies(for: again.children[0], in: again).contains("stars-25"))
    }
}
