import Foundation

public struct Trophy: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let emoji: String
    public let detail: String
    let earned: @Sendable (ReaderStats) -> Bool

    public static func == (a: Trophy, b: Trophy) -> Bool { a.id == b.id }
    public func hash(into h: inout Hasher) { h.combine(id) }

    public func isEarned(_ stats: ReaderStats) -> Bool { earned(stats) }

    public static let all: [Trophy] = [
        Trophy(id: "first-story", name: "First Flight", emoji: "🎈", detail: "Finish your first story") { $0.storiesFinished >= 1 },
        Trophy(id: "five-stories", name: "Bookworm", emoji: "🐛", detail: "Finish 5 stories") { $0.storiesFinished >= 5 },
        Trophy(id: "twenty-stories", name: "Story Collector", emoji: "📚", detail: "Finish 20 stories") { $0.storiesFinished >= 20 },
        Trophy(id: "fifty-stories", name: "Library Legend", emoji: "🏛️", detail: "Finish 50 stories") { $0.storiesFinished >= 50 },
        Trophy(id: "perfect-quiz", name: "Sharp Eyes", emoji: "🎯", detail: "Get every question right the first time") { $0.perfectQuizzes >= 1 },
        Trophy(id: "perfect-ten", name: "Quiz Whiz", emoji: "🧠", detail: "10 perfect quizzes") { $0.perfectQuizzes >= 10 },
        Trophy(id: "solo-flight", name: "Solo Flight", emoji: "🛫", detail: "Read a whole story without Hear word") { $0.soloStories >= 1 },
        Trophy(id: "streak-3", name: "On a Roll", emoji: "🔥", detail: "Read 3 days in a row") { $0.bestStreak >= 3 },
        Trophy(id: "streak-7", name: "Week Warrior", emoji: "🗓️", detail: "Read 7 days in a row") { $0.bestStreak >= 7 },
        Trophy(id: "words-1k", name: "Thousand Words", emoji: "🔤", detail: "Read 1,000 words aloud") { $0.wordsRead >= 1_000 },
        Trophy(id: "words-10k", name: "Word Mountain", emoji: "⛰️", detail: "Read 10,000 words aloud") { $0.wordsRead >= 10_000 },
        Trophy(id: "words-50k", name: "Word Galaxy", emoji: "🌌", detail: "Read 50,000 words aloud") { $0.wordsRead >= 50_000 },
        Trophy(id: "facts-5", name: "Fact Finder", emoji: "🔬", detail: "Finish 5 true-facts stories") { $0.nonfictionFinished >= 5 },
        Trophy(id: "stars-25", name: "Star Gazer", emoji: "🌟", detail: "Have 25 stars") { $0.totalStars >= 25 },
        Trophy(id: "stars-100", name: "Star Catcher", emoji: "💫", detail: "Have 100 stars") { $0.totalStars >= 100 },
        Trophy(id: "stars-250", name: "Constellation", emoji: "🌠", detail: "Have 250 stars") { $0.totalStars >= 250 },
        Trophy(id: "practice-10", name: "Word Wizard", emoji: "🪄", detail: "Master 10 practice words") { $0.wordsMastered >= 10 },
        Trophy(id: "made-for-me", name: "Starring Me", emoji: "⭐️", detail: "Read a story written just for you") { $0.generatedFinished >= 1 },
        Trophy(id: "level-4", name: "Taking Off", emoji: "🛩️", detail: "Reach level 4") { $0.level >= 4 },
        Trophy(id: "level-8", name: "High Flyer", emoji: "☁️", detail: "Reach level 8") { $0.level >= 8 },
        Trophy(id: "level-12", name: "Eagle Eye", emoji: "🦅", detail: "Reach level 12") { $0.level >= 12 }
    ]
}

public struct Avatar: Sendable, Hashable, Identifiable {
    public let emoji: String
    public let name: String
    public let xpNeeded: Int
    public var id: String { emoji }

    public static let all: [Avatar] = [
        Avatar(emoji: "🐣", name: "Chick", xpNeeded: 0),
        Avatar(emoji: "🦉", name: "Owl", xpNeeded: 0),
        Avatar(emoji: "🐱", name: "Cat", xpNeeded: 0),
        Avatar(emoji: "🦊", name: "Fox", xpNeeded: 150),
        Avatar(emoji: "🐢", name: "Turtle", xpNeeded: 400),
        Avatar(emoji: "🐙", name: "Octopus", xpNeeded: 800),
        Avatar(emoji: "🦄", name: "Unicorn", xpNeeded: 1_400),
        Avatar(emoji: "🐉", name: "Dragon", xpNeeded: 2_200),
        Avatar(emoji: "🚀", name: "Rocket", xpNeeded: 3_200),
        Avatar(emoji: "🦁", name: "Lion", xpNeeded: 4_500),
        Avatar(emoji: "🐋", name: "Whale", xpNeeded: 6_000),
        Avatar(emoji: "🤖", name: "Robot", xpNeeded: 8_000),
        Avatar(emoji: "🦅", name: "Eagle", xpNeeded: 11_000),
        Avatar(emoji: "👑", name: "Crown", xpNeeded: 15_000)
    ]

    public static func unlocked(xp: Int) -> [Avatar] { all.filter { $0.xpNeeded <= xp } }
}

/// A coloured ring around the avatar, unlocked with XP.
public struct Ring: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    /// #RRGGBB, or two colours "#A,#B" for a gradient ring.
    public let colors: [String]
    public let xpNeeded: Int

    public static let all: [Ring] = [
        Ring(id: "plain", name: "Plain", colors: ["#FFFFFF"], xpNeeded: 0),
        Ring(id: "sunny", name: "Sunny", colors: ["#F4B740"], xpNeeded: 0),
        Ring(id: "mint", name: "Mint", colors: ["#3FBF9B"], xpNeeded: 300),
        Ring(id: "coral", name: "Coral", colors: ["#F07B5F"], xpNeeded: 700),
        Ring(id: "ocean", name: "Ocean", colors: ["#2F8FD8", "#43C6C9"], xpNeeded: 1_500),
        Ring(id: "berry", name: "Berry", colors: ["#B05CD6", "#F06C9B"], xpNeeded: 2_800),
        Ring(id: "rainbow", name: "Rainbow", colors: ["#F07B5F", "#F4B740", "#3FBF9B", "#2F8FD8", "#B05CD6"], xpNeeded: 5_000),
        Ring(id: "gold", name: "Gold", colors: ["#E8A317", "#FFE08A"], xpNeeded: 9_000)
    ]

    public static func unlocked(xp: Int) -> [Ring] { all.filter { $0.xpNeeded <= xp } }
    public static func named(_ id: String) -> Ring { all.first { $0.id == id } ?? all[0] }
}

/// A background behind the avatar, unlocked with XP.
public struct Backdrop: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let colors: [String]
    public let xpNeeded: Int

    public static let all: [Backdrop] = [
        Backdrop(id: "cream", name: "Cream", colors: ["#FFF4D6", "#FFE7B0"], xpNeeded: 0),
        Backdrop(id: "sky", name: "Sky", colors: ["#DDF0FF", "#B8DCF7"], xpNeeded: 0),
        Backdrop(id: "meadow", name: "Meadow", colors: ["#E3F6D8", "#BFE6A8"], xpNeeded: 250),
        Backdrop(id: "peach", name: "Peach", colors: ["#FFE3D6", "#FFC2A8"], xpNeeded: 600),
        Backdrop(id: "lilac", name: "Lilac", colors: ["#EFE3FF", "#D4BFF7"], xpNeeded: 1_200),
        Backdrop(id: "lagoon", name: "Lagoon", colors: ["#CFF3F0", "#8FD9D3"], xpNeeded: 2_000),
        Backdrop(id: "sunset", name: "Sunset", colors: ["#FFD9A8", "#F59E9E"], xpNeeded: 3_500),
        Backdrop(id: "space", name: "Space", colors: ["#2B2F6B", "#5B3F8C"], xpNeeded: 6_000)
    ]

    public static func unlocked(xp: Int) -> [Backdrop] { all.filter { $0.xpNeeded <= xp } }
    public static func named(_ id: String) -> Backdrop { all.first { $0.id == id } ?? all[0] }
}

public struct ReaderStats: Sendable, Hashable {
    public var storiesFinished = 0
    public var distinctStories = 0
    public var perfectQuizzes = 0
    public var soloStories = 0
    public var wordsRead = 0
    public var nonfictionFinished = 0
    public var generatedFinished = 0
    public var totalStars = 0
    public var xp = 0
    public var currentStreak = 0
    public var bestStreak = 0
    public var level = 1
    /// Stars from stories plus practice bonuses, before spending.
    public var starsEarned = 0
    public var starsSpent = 0
    public var wordsMastered = 0

    public init() {}
}

public enum Progression {
    /// 3 stars: every question right first time. 2: at least half. 1: finished.
    public static func stars(firstTryCorrect: Int, questionCount: Int) -> Int {
        guard questionCount > 0 else { return 3 }
        if firstTryCorrect >= questionCount { return 3 }
        if firstTryCorrect * 2 >= questionCount { return 2 }
        return 1
    }

    /// XP: a point per word read, 20 per star, 25 for finishing.
    public static func xp(wordsRead: Int, stars: Int) -> Int {
        wordsRead + 20 * stars + 25
    }

    public static func stats(for child: ChildProfile, records: [ReadingRecord], now: Date = Date(), calendar: Calendar = .current) -> ReaderStats {
        let mine = records.filter { $0.childID == child.id }
        var s = ReaderStats()
        s.level = child.level
        s.storiesFinished = mine.count
        s.distinctStories = Set(mine.map(\.storyID)).count
        s.perfectQuizzes = mine.filter(\.perfectQuiz).count
        s.soloStories = mine.filter { $0.hearWordCount == 0 }.count
        s.wordsRead = mine.reduce(0) { $0 + $1.wordsRead }
        s.nonfictionFinished = mine.filter { $0.genre == .nonfiction }.count
        s.generatedFinished = mine.filter(\.generated).count
        s.totalStars = mine.reduce(0) { $0 + $1.stars }
        s.xp = mine.reduce(0) { $0 + $1.xp }
        let streaks = streaks(dates: mine.map(\.date), now: now, calendar: calendar)
        s.currentStreak = streaks.current
        s.bestStreak = streaks.best
        return s
    }

    /// Days in a row with at least one story. The current streak survives until a full day is missed.
    public static func streaks(dates: [Date], now: Date = Date(), calendar: Calendar = .current) -> (current: Int, best: Int) {
        let days = Set(dates.map { calendar.startOfDay(for: $0) }).sorted()
        guard !days.isEmpty else { return (0, 0) }
        var best = 1, run = 1
        for i in 1..<days.count {
            let gap = calendar.dateComponents([.day], from: days[i - 1], to: days[i]).day ?? 0
            run = gap == 1 ? run + 1 : 1
            best = max(best, run)
        }
        let today = calendar.startOfDay(for: now)
        let sinceLast = calendar.dateComponents([.day], from: days.last!, to: today).day ?? 0
        return (sinceLast <= 1 ? run : 0, best)
    }

    public static func earnedTrophies(_ stats: ReaderStats) -> [Trophy] {
        Trophy.all.filter { $0.isEarned(stats) }
    }

    /// Full stats from the family data. `totalStars` is the spendable balance:
    /// stars earned (stories + practice bonuses) minus stars traded for skips.
    public static func stats(for child: ChildProfile, in data: FamilyData, now: Date = Date(), calendar: Calendar = .current) -> ReaderStats {
        var s = stats(for: child, records: data.records, now: now, calendar: calendar)
        let wallet = data.wallet(for: child.id)
        s.xp += wallet.bonusXP
        s.starsEarned = s.totalStars + wallet.bonusStars
        s.starsSpent = data.starSpends.filter { $0.childID == child.id }.reduce(0) { $0 + $1.stars }
        s.totalStars = max(0, s.starsEarned - s.starsSpent)
        s.wordsMastered = data.practice.filter { $0.childID == child.id && $0.isMastered }.count
        return s
    }

    /// Trophies the child has: ones they qualify for now plus ones unlocked before (never revoked).
    public static func trophies(for child: ChildProfile, in data: FamilyData, now: Date = Date(), calendar: Calendar = .current) -> Set<String> {
        let current = Set(earnedTrophies(stats(for: child, in: data, now: now, calendar: calendar)).map(\.id))
        return current.union(data.trophyUnlocks.filter { $0.childID == child.id }.map(\.trophyID))
    }

    /// Records any newly qualified trophies so they stay unlocked. Returns the new ones.
    @discardableResult
    public static func syncTrophies(childID: UUID, data: inout FamilyData, now: Date = Date(), calendar: Calendar = .current) -> [Trophy] {
        guard let child = data.children.first(where: { $0.id == childID }) else { return [] }
        let had = Set(data.trophyUnlocks.filter { $0.childID == childID }.map(\.trophyID))
        let new = earnedTrophies(stats(for: child, in: data, now: now, calendar: calendar)).filter { !had.contains($0.id) }
        data.trophyUnlocks += new.map { TrophyUnlock(childID: childID, trophyID: $0.id, date: now) }
        return new
    }

    /// Stars needed at a level before moving up: two per required story, so readers who never spend
    /// meet it naturally, but stars traded for skips at this level set progress back.
    public static func starsToLevelUp(needed: Int) -> Int { 2 * max(1, needed) }

    /// Stars earned from stories at the child's current level minus stars spent while at that level.
    public static func levelStars(child: ChildProfile, data: FamilyData) -> Int {
        let earned = data.records.filter { $0.childID == child.id && $0.level == child.level }.reduce(0) { $0 + $1.stars }
        let spent = data.starSpends.filter { $0.childID == child.id && $0.level == child.level }.reduce(0) { $0 + $1.stars }
        return max(0, earned - spent)
    }

    public static func levelProgress(child: ChildProfile, data: FamilyData) -> LevelProgress {
        let needed = max(1, data.settings.storiesToLevelUp)
        let base = levelProgress(child: child, records: data.records, needed: needed)
        return LevelProgress(stories: base.done, storiesNeeded: needed,
                             stars: min(levelStars(child: child, data: data), starsToLevelUp(needed: needed)),
                             starsNeeded: starsToLevelUp(needed: needed))
    }

    public static func shouldLevelUp(child: ChildProfile, data: FamilyData) -> Bool {
        guard shouldLevelUp(child: child, records: data.records, needed: data.settings.storiesToLevelUp) else { return false }
        return levelStars(child: child, data: data) >= starsToLevelUp(needed: data.settings.storiesToLevelUp)
    }

    /// The child moves up once they've finished `needed` different stories at their level
    /// with at least two stars, unless a parent locked their level.
    public static func shouldLevelUp(child: ChildProfile, records: [ReadingRecord], needed: Int) -> Bool {
        guard !child.levelLocked, child.level < Level.count else { return false }
        let good = Set(records.filter { $0.childID == child.id && $0.level == child.level && $0.stars >= 2 }.map(\.storyID))
        return good.count >= max(1, needed)
    }

    /// Stories at the current level with 2+ stars, for the progress bar to the next level.
    public static func levelProgress(child: ChildProfile, records: [ReadingRecord], needed: Int) -> (done: Int, needed: Int) {
        let good = Set(records.filter { $0.childID == child.id && $0.level == child.level && $0.stars >= 2 }.map(\.storyID))
        return (min(good.count, needed), needed)
    }
}

public struct LevelProgress: Sendable, Hashable {
    public var stories: Int
    public var storiesNeeded: Int
    public var stars: Int
    public var starsNeeded: Int
    public var fraction: Double {
        (Double(stories) / Double(max(storiesNeeded, 1)) + Double(stars) / Double(max(starsNeeded, 1))) / 2
    }
    public var isComplete: Bool { stories >= storiesNeeded && stars >= starsNeeded }

    public init(stories: Int, storiesNeeded: Int, stars: Int, starsNeeded: Int) {
        self.stories = stories
        self.storiesNeeded = storiesNeeded
        self.stars = stars
        self.starsNeeded = starsNeeded
    }
}

/// Everything that changed when a story was finished, for the celebration screen.
public struct CompletionResult: Sendable {
    public var record: ReadingRecord
    public var reward: Reward
    public var newTrophies: [Trophy]
    public var newAvatars: [Avatar]
    public var leveledUpTo: Int?
}

public enum Completion {
    /// Records a finished story: works out stars, XP and rewards, adds the reading record
    /// and ledger entry, levels the child up if due, and reports what's new.
    public static func finish(
        story: Story, childID: UUID, data: inout FamilyData, questionCount: Int, firstTryCorrect: Int,
        hearWordCount: Int, durationSeconds: Int, now: Date = Date(), calendar: Calendar = .current
    ) -> CompletionResult? {
        guard let idx = data.children.firstIndex(where: { $0.id == childID }) else { return nil }
        let child = data.children[idx]
        Progression.syncTrophies(childID: childID, data: &data, now: now, calendar: calendar)
        let before = Progression.stats(for: child, in: data, now: now, calendar: calendar)
        let avatarsBefore = Set(Avatar.unlocked(xp: before.xp).map(\.id))

        let stars = Progression.stars(firstTryCorrect: firstTryCorrect, questionCount: questionCount)
        let words = story.wordCount
        let xp = Progression.xp(wordsRead: words, stars: stars)
        let isReread = data.records.contains { $0.childID == childID && $0.storyID == story.id }
        let reward = RewardEngine.reward(
            settings: child.rewards, level: story.level,
            perfectQuiz: questionCount > 0 && firstTryCorrect == questionCount, isReread: isReread,
            earnedToday: RewardEngine.earnedToday(ledger: data.ledger, childID: childID, now: now, calendar: calendar))

        let record = ReadingRecord(
            childID: childID, storyID: story.id, storyTitle: story.title, level: story.level, genre: story.genre,
            generated: story.isGenerated, date: now, wordsRead: words, questionCount: questionCount,
            firstTryCorrect: firstTryCorrect, hearWordCount: hearWordCount, durationSeconds: durationSeconds,
            stars: stars, xp: xp, minutesEarned: reward.minutes, centsEarned: reward.cents)
        data.records.append(record)
        if !reward.isEmpty {
            data.ledger.append(LedgerEntry(childID: childID, date: now, kind: .earned, minutes: reward.minutes,
                                           cents: reward.cents, note: story.title, recordID: record.id))
        }

        var leveledUp: Int?
        if Progression.shouldLevelUp(child: data.children[idx], data: data) {
            data.children[idx].level += 1
            leveledUp = data.children[idx].level
        }

        let after = Progression.stats(for: data.children[idx], in: data, now: now, calendar: calendar)
        let newTrophies = Progression.syncTrophies(childID: childID, data: &data, now: now, calendar: calendar)
        let newAvatars = Avatar.unlocked(xp: after.xp).filter { !avatarsBefore.contains($0.id) }
        return CompletionResult(record: record, reward: reward, newTrophies: newTrophies, newAvatars: newAvatars, leveledUpTo: leveledUp)
    }
}
