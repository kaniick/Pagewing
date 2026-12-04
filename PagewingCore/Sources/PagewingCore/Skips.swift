import Foundation

/// Stars traded for a pack of skips. `level` is the reader's level at the time, so the trade
/// sets back progress at that level only.
public struct StarSpend: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var childID: UUID
    public var date: Date
    public var stars: Int
    public var skips: Int
    public var level: Int

    public init(id: UUID = UUID(), childID: UUID, date: Date = Date(), stars: Int, skips: Int, level: Int) {
        self.id = id
        self.childID = childID
        self.date = date
        self.stars = stars
        self.skips = skips
        self.level = level
    }
}

/// Per-child counters: skips bought and not yet used, plus bonuses earned by mastering practice words.
public struct SkipWallet: Codable, Sendable, Hashable {
    public var childID: UUID
    public var bankedSkips: Int
    public var bonusStars: Int
    public var bonusXP: Int

    public init(childID: UUID, bankedSkips: Int = 0, bonusStars: Int = 0, bonusXP: Int = 0) {
        self.childID = childID
        self.bankedSkips = bankedSkips
        self.bonusStars = bonusStars
        self.bonusXP = bonusXP
    }
}

public struct TrophyUnlock: Codable, Sendable, Hashable {
    public var childID: UUID
    public var trophyID: String
    public var date: Date

    public init(childID: UUID, trophyID: String, date: Date = Date()) {
        self.childID = childID
        self.trophyID = trophyID
        self.date = date
    }
}

/// A word to practise: skipped while reading, or added by a parent.
public struct PracticeWord: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var childID: UUID
    /// Matching form ("dont"); one entry per word per child.
    public var word: String
    /// As printed, without surrounding punctuation ("Don't").
    public var display: String
    /// The sentence it was skipped in, and the story.
    public var sentence: String
    public var storyID: String?
    public var storyTitle: String?
    public var skipCount: Int
    public var firstSkipped: Date
    public var lastSkipped: Date
    /// Practice sessions in which the word was said correctly (one success per session counts).
    public var successSessions: [UUID]
    public var successDates: [Date]
    /// Practice sessions in which the word was spelled correctly (one per session counts).
    public var spellSessions: [UUID]
    public var spellDates: [Date]
    public var masteredAt: Date?
    public var addedByParent: Bool

    public static let sessionsToMaster = 3

    public init(id: UUID = UUID(), childID: UUID, word: String, display: String, sentence: String = "", storyID: String? = nil,
                storyTitle: String? = nil, skipCount: Int = 0, date: Date = Date(), addedByParent: Bool = false) {
        self.id = id
        self.childID = childID
        self.word = word
        self.display = display
        self.sentence = sentence
        self.storyID = storyID
        self.storyTitle = storyTitle
        self.skipCount = skipCount
        self.firstSkipped = date
        self.lastSkipped = date
        self.successSessions = []
        self.successDates = []
        self.spellSessions = []
        self.spellDates = []
        self.masteredAt = nil
        self.addedByParent = addedByParent
    }

    public var isMastered: Bool { masteredAt != nil }
    /// Say progress (sessions said correctly), capped at the mastery target.
    public var successes: Int { min(successSessions.count, Self.sessionsToMaster) }
    public var saySuccesses: Int { successes }
    public var spellSuccesses: Int { min(spellSessions.count, Self.sessionsToMaster) }

    enum CodingKeys: String, CodingKey {
        case id, childID, word, display, sentence, storyID, storyTitle, skipCount, firstSkipped, lastSkipped,
             successSessions, successDates, spellSessions, spellDates, masteredAt, addedByParent
    }

    // Spelling progress arrived in build 107: older lists start at 0 and keep their mastery.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        childID = try c.decode(UUID.self, forKey: .childID)
        word = try c.decode(String.self, forKey: .word)
        display = try c.decodeIfPresent(String.self, forKey: .display) ?? word
        sentence = try c.decodeIfPresent(String.self, forKey: .sentence) ?? ""
        storyID = try c.decodeIfPresent(String.self, forKey: .storyID)
        storyTitle = try c.decodeIfPresent(String.self, forKey: .storyTitle)
        skipCount = try c.decodeIfPresent(Int.self, forKey: .skipCount) ?? 0
        firstSkipped = try c.decodeIfPresent(Date.self, forKey: .firstSkipped) ?? Date()
        lastSkipped = try c.decodeIfPresent(Date.self, forKey: .lastSkipped) ?? firstSkipped
        successSessions = try c.decodeIfPresent([UUID].self, forKey: .successSessions) ?? []
        successDates = try c.decodeIfPresent([Date].self, forKey: .successDates) ?? []
        spellSessions = try c.decodeIfPresent([UUID].self, forKey: .spellSessions) ?? []
        spellDates = try c.decodeIfPresent([Date].self, forKey: .spellDates) ?? []
        masteredAt = try c.decodeIfPresent(Date.self, forKey: .masteredAt)
        addedByParent = try c.decodeIfPresent(Bool.self, forKey: .addedByParent) ?? false
    }
}

/// A word skipped while reading, before it goes on the practice list.
public struct SkippedWord: Sendable, Hashable {
    public var display: String
    public var word: String
    public var sentence: String

    public init(display: String, word: String, sentence: String) {
        self.display = display
        self.word = word
        self.sentence = sentence
    }

    /// Builds one from a page's tokens and the skipped index, including the sentence around it.
    public init(tokens: [WordToken], index: Int) {
        let t = tokens[index]
        display = Self.clean(t.display)
        word = t.normalized
        sentence = Self.sentence(in: tokens, at: index)
    }

    static func clean(_ s: String) -> String {
        s.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols).union(.whitespaces))
    }

    static func endsSentence(_ s: String) -> Bool {
        let core = s.trimmingCharacters(in: CharacterSet(charactersIn: "\"'”’)»"))
        return core.hasSuffix(".") || core.hasSuffix("!") || core.hasSuffix("?")
    }

    public static func sentence(in tokens: [WordToken], at index: Int) -> String {
        guard tokens.indices.contains(index) else { return "" }
        var start = index
        while start > 0 && !endsSentence(tokens[start - 1].display) && tokens[start - 1].paragraph == tokens[index].paragraph { start -= 1 }
        var end = index
        while end < tokens.count - 1 && !endsSentence(tokens[end].display) && tokens[end + 1].paragraph == tokens[index].paragraph { end += 1 }
        return tokens[start...end].map(\.display).joined(separator: " ")
    }
}

/// How many skips a reader has in the current story.
public struct SkipBudget: Sendable, Hashable {
    public var freeLeft: Int
    public var banked: Int
    public var total: Int { freeLeft + banked }

    public init(freeLeft: Int, banked: Int) {
        self.freeLeft = freeLeft
        self.banked = banked
    }
}

public enum Skips {
    public static func budget(settings: RewardSettings, freeUsedThisStory: Int, banked: Int) -> SkipBudget {
        SkipBudget(freeLeft: max(0, settings.freeSkipsPerStory - freeUsedThisStory), banked: max(0, banked))
    }

    /// Uses one skip: a free one first, then a banked one. Returns false when none are left.
    /// `freeUsed` is the count for this story, kept by the reading session.
    public static func use(childID: UUID, freeUsed: inout Int, data: inout FamilyData) -> Bool {
        guard let child = data.children.first(where: { $0.id == childID }) else { return false }
        if freeUsed < child.rewards.freeSkipsPerStory {
            freeUsed += 1
            return true
        }
        var w = data.wallet(for: childID)
        guard w.bankedSkips > 0 else { return false }
        w.bankedSkips -= 1
        data.setWallet(w)
        return true
    }

    public enum BuyResult: Equatable, Sendable { case bought(skips: Int), notAllowed, notEnoughStars(need: Int, have: Int) }

    public static func canBuy(childID: UUID, data: FamilyData) -> BuyResult {
        guard let child = data.children.first(where: { $0.id == childID }) else { return .notAllowed }
        let r = child.rewards
        guard r.allowBuyingSkips, r.skipPackStars > 0, r.skipPackSize > 0 else { return .notAllowed }
        let have = Progression.stats(for: child, in: data).totalStars
        return have >= r.skipPackStars ? .bought(skips: r.skipPackSize) : .notEnoughStars(need: r.skipPackStars, have: have)
    }

    /// Trades a pack's price in stars for banked skips. Already-unlocked trophies are kept first,
    /// so spending never takes a trophy away.
    @discardableResult
    public static func buy(childID: UUID, data: inout FamilyData, now: Date = Date()) -> BuyResult {
        let check = canBuy(childID: childID, data: data)
        guard case .bought = check, let child = data.children.first(where: { $0.id == childID }) else { return check }
        Progression.syncTrophies(childID: childID, data: &data, now: now)
        data.starSpends.append(StarSpend(childID: childID, date: now, stars: child.rewards.skipPackStars,
                                         skips: child.rewards.skipPackSize, level: child.level))
        var w = data.wallet(for: childID)
        w.bankedSkips += child.rewards.skipPackSize
        data.setWallet(w)
        return check
    }
}

public enum Practice {
    public static let masteryXP = 15
    public static let masteryStars = 1

    /// Adds skipped words to the child's practice list, merging repeats (count and dates).
    /// A mastered word that's skipped again goes back into practice.
    public static func record(_ words: [SkippedWord], story: Story?, childID: UUID, data: inout FamilyData, now: Date = Date()) {
        for w in words where !w.word.isEmpty {
            if let i = data.practice.firstIndex(where: { $0.childID == childID && $0.word == w.word }) {
                data.practice[i].skipCount += 1
                data.practice[i].lastSkipped = now
                if !w.sentence.isEmpty { data.practice[i].sentence = w.sentence }
                if let story { data.practice[i].storyID = story.id; data.practice[i].storyTitle = story.title }
                if data.practice[i].isMastered {
                    data.practice[i].masteredAt = nil
                    data.practice[i].successSessions = []
                    data.practice[i].spellSessions = []
                }
            } else {
                data.practice.append(PracticeWord(childID: childID, word: w.word, display: w.display, sentence: w.sentence,
                                                  storyID: story?.id, storyTitle: story?.title, skipCount: 1, date: now))
            }
        }
    }

    /// A parent adds a word by hand. Returns false for empty or duplicate words.
    @discardableResult
    public static func add(_ text: String, childID: UUID, data: inout FamilyData, now: Date = Date()) -> Bool {
        let display = SkippedWord.clean(text)
        let word = Tokenizer.normalize(display)
        guard !word.isEmpty, !data.practice.contains(where: { $0.childID == childID && $0.word == word }) else { return false }
        data.practice.append(PracticeWord(childID: childID, word: word, display: display, date: now, addedByParent: true))
        return true
    }

    public enum Outcome: Equatable, Sendable { case counted(Int), alreadyCountedThisSession, mastered, notFound }

    /// The child said the word correctly. Counts once per practice session.
    @discardableResult
    public static func success(wordID: UUID, session: UUID, data: inout FamilyData, now: Date = Date()) -> Outcome {
        record(.say, wordID: wordID, session: session, data: &data, now: now)
    }

    /// The child spelled the word correctly. Counts once per practice session.
    @discardableResult
    public static func spelled(wordID: UUID, session: UUID, data: inout FamilyData, now: Date = Date()) -> Outcome {
        record(.spell, wordID: wordID, session: session, data: &data, now: now)
    }

    public enum Skill: Sendable { case say, spell }

    /// Whether a word is ready to master: said in 3 sessions, and spelled in 3 when the child's spelling step is on.
    public static func meetsMastery(_ w: PracticeWord, spellingEnabled: Bool) -> Bool {
        w.successSessions.count >= PracticeWord.sessionsToMaster
            && (!spellingEnabled || w.spellSessions.count >= PracticeWord.sessionsToMaster)
    }

    static func record(_ skill: Skill, wordID: UUID, session: UUID, data: inout FamilyData, now: Date) -> Outcome {
        guard let i = data.practice.firstIndex(where: { $0.id == wordID }) else { return .notFound }
        guard !data.practice[i].isMastered else { return .mastered }
        let count: Int
        switch skill {
        case .say:
            guard !data.practice[i].successSessions.contains(session) else { return .alreadyCountedThisSession }
            data.practice[i].successSessions.append(session)
            data.practice[i].successDates.append(now)
            count = data.practice[i].successSessions.count
        case .spell:
            guard !data.practice[i].spellSessions.contains(session) else { return .alreadyCountedThisSession }
            data.practice[i].spellSessions.append(session)
            data.practice[i].spellDates.append(now)
            count = data.practice[i].spellSessions.count
        }
        let childID = data.practice[i].childID
        let spelling = data.children.first { $0.id == childID }?.spellingEnabled ?? true
        guard meetsMastery(data.practice[i], spellingEnabled: spelling) else { return .counted(min(count, PracticeWord.sessionsToMaster)) }
        data.practice[i].masteredAt = now
        var w = data.wallet(for: childID)
        w.bonusXP += masteryXP
        w.bonusStars += masteryStars
        data.setWallet(w)
        Progression.syncTrophies(childID: childID, data: &data, now: now)
        return .mastered
    }

    /// Words to practise first: not mastered, most skipped, most recent.
    public static func list(for childID: UUID, data: FamilyData) -> [PracticeWord] {
        data.practice.filter { $0.childID == childID }.sorted { a, b in
            if a.isMastered != b.isMastered { return !a.isMastered }
            if a.skipCount != b.skipCount { return a.skipCount > b.skipCount }
            return a.lastSkipped > b.lastSkipped
        }
    }
}

extension FamilyData {
    public func wallet(for childID: UUID) -> SkipWallet {
        wallets.first { $0.childID == childID } ?? SkipWallet(childID: childID)
    }

    public mutating func setWallet(_ w: SkipWallet) {
        if let i = wallets.firstIndex(where: { $0.childID == w.childID }) { wallets[i] = w } else { wallets.append(w) }
    }
}
