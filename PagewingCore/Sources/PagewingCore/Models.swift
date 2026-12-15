import Foundation

// MARK: - Stories

public enum Genre: String, Codable, Sendable, CaseIterable {
    case fiction, nonfiction, poem

    public var label: String {
        switch self {
        case .fiction: "Story"
        case .nonfiction: "True facts"
        case .poem: "Poem"
        }
    }
}

public struct Question: Codable, Sendable, Hashable {
    public var prompt: String
    public var choices: [String]
    /// Index into `choices` of the right answer.
    public var answer: Int

    public init(prompt: String, choices: [String], answer: Int) {
        self.prompt = prompt
        self.choices = choices
        self.answer = answer
    }

    public var isValid: Bool {
        !prompt.trimmingCharacters(in: .whitespaces).isEmpty
            && choices.count >= 2 && choices.count <= 4
            && choices.indices.contains(answer)
            && Set(choices.map { $0.lowercased() }).count == choices.count
    }
}

public struct Story: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var level: Int
    public var genre: Genre
    /// Placeholder cover art until real illustrations ship (see docs/illustrations.md).
    public var emoji: String
    /// Cover colour as #RRGGBB.
    public var color: String
    public var summary: String
    /// Each page is read aloud in one go. Blank lines split a page into paragraphs.
    public var pages: [String]
    public var questions: [Question]
    public var tags: [String]
    /// Names in the story the recogniser may not know; any word spoken at their
    /// position counts.
    public var names: [String]
    /// Set for personalised AI stories: the child it was written for.
    public var childID: UUID?
    /// AI stories stay hidden from the child until a parent approves them.
    public var approved: Bool?
    public var createdAt: Date?

    public init(
        id: String, title: String, level: Int, genre: Genre, emoji: String, color: String,
        summary: String, pages: [String], questions: [Question], tags: [String] = [],
        names: [String] = [], childID: UUID? = nil, approved: Bool? = nil, createdAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.level = level
        self.genre = genre
        self.emoji = emoji
        self.color = color
        self.summary = summary
        self.pages = pages
        self.questions = questions
        self.tags = tags
        self.names = names
        self.childID = childID
        self.approved = approved
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, title, level, genre, emoji, color, summary, pages, questions, tags, names, childID, approved, createdAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        level = try c.decode(Int.self, forKey: .level)
        genre = try c.decodeIfPresent(Genre.self, forKey: .genre) ?? .fiction
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji) ?? "📖"
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? "#5B8DEF"
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        pages = try c.decode([String].self, forKey: .pages)
        questions = try c.decodeIfPresent([Question].self, forKey: .questions) ?? []
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        names = try c.decodeIfPresent([String].self, forKey: .names) ?? []
        childID = try c.decodeIfPresent(UUID.self, forKey: .childID)
        approved = try c.decodeIfPresent(Bool.self, forKey: .approved)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
    }

    public var isGenerated: Bool { childID != nil }

    public var wordCount: Int {
        pages.reduce(0) { $0 + Tokenizer.tokens(in: $1).count }
    }
}

// MARK: - Children

public enum FontChoice: String, Codable, Sendable, CaseIterable {
    case standard, lexend, openDyslexic

    public var label: String {
        switch self {
        case .standard: "Rounded"
        case .lexend: "Lexend"
        case .openDyslexic: "OpenDyslexic"
        }
    }
}

public struct RewardSettings: Codable, Sendable, Hashable {
    public var screenTimeEnabled: Bool
    public var moneyEnabled: Bool
    /// Minutes of screen time per finished story, indexed by level - 1.
    public var minutesPerLevel: [Int]
    /// Pocket money per finished story in cents, indexed by level - 1.
    public var centsPerLevel: [Int]
    /// Extra reward, in percent, when every question is right the first time.
    public var firstTryBonusPercent: Int
    public var dailyMaxMinutes: Int
    public var dailyMaxCents: Int
    /// When false, reading a story again earns stars and XP but no minutes or money.
    public var rewardRereads: Bool
    public var currencyCode: String
    /// Skip word uses allowed free in each story (0 turns free skips off).
    public var freeSkipsPerStory: Int
    /// Lets the reader trade stars for extra skips that carry over between stories.
    public var allowBuyingSkips: Bool
    /// Price of one skip pack in stars, and how many skips a pack holds.
    public var skipPackStars: Int
    public var skipPackSize: Int

    public static let defaultFreeSkips = 2
    public static let defaultSkipPackStars = 15
    public static let defaultSkipPackSize = 3

    public init(
        screenTimeEnabled: Bool = true, moneyEnabled: Bool = false,
        minutesPerLevel: [Int] = RewardSettings.defaultMinutes,
        centsPerLevel: [Int] = RewardSettings.defaultCents,
        firstTryBonusPercent: Int = 50, dailyMaxMinutes: Int = 60, dailyMaxCents: Int = 300,
        rewardRereads: Bool = false, currencyCode: String = "USD",
        freeSkipsPerStory: Int = RewardSettings.defaultFreeSkips, allowBuyingSkips: Bool = true,
        skipPackStars: Int = RewardSettings.defaultSkipPackStars, skipPackSize: Int = RewardSettings.defaultSkipPackSize
    ) {
        self.freeSkipsPerStory = freeSkipsPerStory
        self.allowBuyingSkips = allowBuyingSkips
        self.skipPackStars = skipPackStars
        self.skipPackSize = skipPackSize
        self.screenTimeEnabled = screenTimeEnabled
        self.moneyEnabled = moneyEnabled
        self.minutesPerLevel = minutesPerLevel
        self.centsPerLevel = centsPerLevel
        self.firstTryBonusPercent = firstTryBonusPercent
        self.dailyMaxMinutes = dailyMaxMinutes
        self.dailyMaxCents = dailyMaxCents
        self.rewardRereads = rewardRereads
        self.currencyCode = currencyCode
    }

    enum CodingKeys: String, CodingKey {
        case screenTimeEnabled, moneyEnabled, minutesPerLevel, centsPerLevel, firstTryBonusPercent, dailyMaxMinutes,
             dailyMaxCents, rewardRereads, currencyCode, freeSkipsPerStory, allowBuyingSkips, skipPackStars, skipPackSize
    }

    // Skip settings arrived in build 105; older files decode with the defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        screenTimeEnabled = try c.decodeIfPresent(Bool.self, forKey: .screenTimeEnabled) ?? true
        moneyEnabled = try c.decodeIfPresent(Bool.self, forKey: .moneyEnabled) ?? false
        minutesPerLevel = try c.decodeIfPresent([Int].self, forKey: .minutesPerLevel) ?? Self.defaultMinutes
        centsPerLevel = try c.decodeIfPresent([Int].self, forKey: .centsPerLevel) ?? Self.defaultCents
        firstTryBonusPercent = try c.decodeIfPresent(Int.self, forKey: .firstTryBonusPercent) ?? 50
        dailyMaxMinutes = try c.decodeIfPresent(Int.self, forKey: .dailyMaxMinutes) ?? 60
        dailyMaxCents = try c.decodeIfPresent(Int.self, forKey: .dailyMaxCents) ?? 300
        rewardRereads = try c.decodeIfPresent(Bool.self, forKey: .rewardRereads) ?? false
        currencyCode = try c.decodeIfPresent(String.self, forKey: .currencyCode) ?? "USD"
        freeSkipsPerStory = try c.decodeIfPresent(Int.self, forKey: .freeSkipsPerStory) ?? Self.defaultFreeSkips
        allowBuyingSkips = try c.decodeIfPresent(Bool.self, forKey: .allowBuyingSkips) ?? true
        skipPackStars = try c.decodeIfPresent(Int.self, forKey: .skipPackStars) ?? Self.defaultSkipPackStars
        skipPackSize = try c.decodeIfPresent(Int.self, forKey: .skipPackSize) ?? Self.defaultSkipPackSize
    }

    public static let defaultMinutes = (1...Level.count).map { 4 + $0 }        // 5 … 16
    public static let defaultCents = (1...Level.count).map { 5 + 5 * $0 }      // 10 … 65

    public func minutes(forLevel level: Int) -> Int {
        minutesPerLevel.indices.contains(level - 1) ? minutesPerLevel[level - 1] : (minutesPerLevel.last ?? 0)
    }

    public func cents(forLevel level: Int) -> Int {
        centsPerLevel.indices.contains(level - 1) ? centsPerLevel[level - 1] : (centsPerLevel.last ?? 0)
    }
}

/// The six colour themes a reader can pick. Night is calm and dark for bedtime reading.
public enum ThemeID: String, Codable, Sendable, CaseIterable {
    case lagoon, meadow, sunset, berry, sky, night

    public var label: String {
        switch self {
        case .lagoon: "Lagoon"
        case .meadow: "Meadow"
        case .sunset: "Sunset"
        case .berry: "Berry"
        case .sky: "Sky"
        case .night: "Night"
        }
    }
}

public struct ChildProfile: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    /// First name only. Pagewing never asks for anything more.
    public var firstName: String
    public var age: Int
    public var level: Int
    /// When true the child stays on `level` until a parent changes it.
    public var levelLocked: Bool
    public var avatar: String
    public var interests: [String]
    public var font: FontChoice
    public var textScale: Double
    public var rewards: RewardSettings
    public var createdAt: Date
    public var theme: ThemeID
    /// Avatar ring colour id (see `Ring.all`).
    public var ring: String
    /// Avatar background id (see `Backdrop.all`).
    public var backdrop: String
    /// Practice words: after saying a word, spell it by filling in missing letters.
    public var spellingEnabled: Bool
    /// Most letters blanked in a spelling puzzle (a word shorter than this can be spelled in full).
    public var maxSpellingBlanks: Int

    public static let defaultMaxSpellingBlanks = 3
    /// Read-along forgiveness; nil = automatic (Easy for levels 1–6, Normal after).
    public var readingLeniency: Leniency?
    /// Show a free "I read it" button when the child has been trying a word for a few seconds.
    public var showIReadIt: Bool

    public init(
        id: UUID = UUID(), firstName: String, age: Int, level: Int? = nil, levelLocked: Bool = false,
        avatar: String = Avatar.all[0].emoji, interests: [String] = [], font: FontChoice = .lexend,
        textScale: Double = 1.0, rewards: RewardSettings = RewardSettings(), createdAt: Date = Date(),
        theme: ThemeID = .lagoon, ring: String = Ring.all[0].id, backdrop: String = Backdrop.all[0].id,
        spellingEnabled: Bool = true, maxSpellingBlanks: Int = ChildProfile.defaultMaxSpellingBlanks,
        readingLeniency: Leniency? = nil, showIReadIt: Bool = true
    ) {
        self.readingLeniency = readingLeniency
        self.showIReadIt = showIReadIt
        self.spellingEnabled = spellingEnabled
        self.maxSpellingBlanks = maxSpellingBlanks
        self.id = id
        self.firstName = firstName
        self.age = age
        self.level = level ?? Level.suggested(forAge: age)
        self.levelLocked = levelLocked
        self.avatar = avatar
        self.interests = interests
        self.font = font
        self.textScale = textScale
        self.rewards = rewards
        self.createdAt = createdAt
        self.theme = theme
        self.ring = ring
        self.backdrop = backdrop
    }

    enum CodingKeys: String, CodingKey {
        case id, firstName, age, level, levelLocked, avatar, interests, font, textScale, rewards, createdAt, theme, ring, backdrop,
             spellingEnabled, maxSpellingBlanks, readingLeniency, showIReadIt
    }

    // Fields added after v0.1 decode with defaults so existing family files keep working.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        firstName = try c.decode(String.self, forKey: .firstName)
        age = try c.decode(Int.self, forKey: .age)
        level = try c.decode(Int.self, forKey: .level)
        levelLocked = try c.decodeIfPresent(Bool.self, forKey: .levelLocked) ?? false
        spellingEnabled = try c.decodeIfPresent(Bool.self, forKey: .spellingEnabled) ?? true
        maxSpellingBlanks = try c.decodeIfPresent(Int.self, forKey: .maxSpellingBlanks) ?? Self.defaultMaxSpellingBlanks
        readingLeniency = try c.decodeIfPresent(Leniency.self, forKey: .readingLeniency)
        showIReadIt = try c.decodeIfPresent(Bool.self, forKey: .showIReadIt) ?? true
        avatar = try c.decodeIfPresent(String.self, forKey: .avatar) ?? Avatar.all[0].emoji
        interests = try c.decodeIfPresent([String].self, forKey: .interests) ?? []
        font = try c.decodeIfPresent(FontChoice.self, forKey: .font) ?? .standard
        textScale = try c.decodeIfPresent(Double.self, forKey: .textScale) ?? 1
        rewards = try c.decodeIfPresent(RewardSettings.self, forKey: .rewards) ?? RewardSettings()
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        theme = try c.decodeIfPresent(ThemeID.self, forKey: .theme) ?? .lagoon
        ring = try c.decodeIfPresent(String.self, forKey: .ring) ?? Ring.all[0].id
        backdrop = try c.decodeIfPresent(String.self, forKey: .backdrop) ?? Backdrop.all[0].id
    }
}

// MARK: - History

public struct ReadingRecord: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var childID: UUID
    public var storyID: String
    public var storyTitle: String
    public var level: Int
    public var genre: Genre
    public var generated: Bool
    public var date: Date
    public var wordsRead: Int
    public var questionCount: Int
    public var firstTryCorrect: Int
    public var hearWordCount: Int
    public var durationSeconds: Int
    public var stars: Int
    public var xp: Int
    public var minutesEarned: Int
    public var centsEarned: Int

    public init(
        id: UUID = UUID(), childID: UUID, storyID: String, storyTitle: String, level: Int, genre: Genre,
        generated: Bool, date: Date, wordsRead: Int, questionCount: Int, firstTryCorrect: Int,
        hearWordCount: Int, durationSeconds: Int, stars: Int, xp: Int, minutesEarned: Int, centsEarned: Int
    ) {
        self.id = id
        self.childID = childID
        self.storyID = storyID
        self.storyTitle = storyTitle
        self.level = level
        self.genre = genre
        self.generated = generated
        self.date = date
        self.wordsRead = wordsRead
        self.questionCount = questionCount
        self.firstTryCorrect = firstTryCorrect
        self.hearWordCount = hearWordCount
        self.durationSeconds = durationSeconds
        self.stars = stars
        self.xp = xp
        self.minutesEarned = minutesEarned
        self.centsEarned = centsEarned
    }

    public var perfectQuiz: Bool { questionCount > 0 && firstTryCorrect == questionCount }
}

public enum LedgerKind: String, Codable, Sendable {
    /// Earned by finishing a story (positive amounts).
    case earned
    /// A parent let the child use screen time (negative minutes).
    case granted
    /// A parent paid out pocket money (negative cents).
    case paid
    /// A parent's manual correction, either sign.
    case adjustment
    /// Screen time a parent gave by hand (positive minutes). Never touches stars, XP, levels or trophies.
    case bonus
    /// Screen time a parent took away by hand (negative minutes).
    case deducted
}

public struct LedgerEntry: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var childID: UUID
    public var date: Date
    public var kind: LedgerKind
    public var minutes: Int
    public var cents: Int
    public var note: String
    public var recordID: UUID?
    /// Who gave a manual grant ("Mom", "Dad", "Grown-up"); nil for automatic entries.
    public var givenBy: String?
    /// For manual gifts: false until the child has seen the celebration. nil for everything else.
    public var seenByChild: Bool?

    public init(
        id: UUID = UUID(), childID: UUID, date: Date = Date(), kind: LedgerKind, minutes: Int = 0,
        cents: Int = 0, note: String = "", recordID: UUID? = nil, givenBy: String? = nil, seenByChild: Bool? = nil
    ) {
        self.givenBy = givenBy
        self.seenByChild = seenByChild
        self.id = id
        self.childID = childID
        self.date = date
        self.kind = kind
        self.minutes = minutes
        self.cents = cents
        self.note = note
        self.recordID = recordID
    }
}

// MARK: - App data

public struct AIStorySettings: Codable, Sendable, Hashable {
    /// OpenAI-compatible base URL, e.g. https://api.openai.com/v1 . The API key lives in the Keychain.
    public var baseURL: String
    public var model: String
    /// Put the child's first name in prompts. Off sends "the reader" instead.
    public var includeFirstName: Bool

    public init(baseURL: String = "https://api.openai.com/v1", model: String = "gpt-4o-mini", includeFirstName: Bool = true) {
        self.baseURL = baseURL
        self.model = model
        self.includeFirstName = includeFirstName
    }
}

public struct AppSettings: Codable, Sendable, Hashable {
    /// Stories completed at the current level (with 2+ stars) before moving up.
    public var storiesToLevelUp: Int
    /// Lets the child tap a word to move on when on-device speech recognition isn't available.
    public var allowTapToAdvance: Bool
    public var ai: AIStorySettings
    /// Last "from" picked when giving screen time by hand ("Mom", "Dad", …), so the sheet remembers it.
    public var lastGiver: String?

    public init(storiesToLevelUp: Int = 4, allowTapToAdvance: Bool = false, ai: AIStorySettings = AIStorySettings()) {
        self.storiesToLevelUp = storiesToLevelUp
        self.allowTapToAdvance = allowTapToAdvance
        self.ai = ai
    }
}

public struct FamilyData: Codable, Sendable, Hashable {
    public static let currentSchema = 2

    public var schemaVersion: Int
    public var children: [ChildProfile]
    public var records: [ReadingRecord]
    public var ledger: [LedgerEntry]
    public var generatedStories: [Story]
    public var settings: AppSettings
    /// Stars traded for skips, oldest first.
    public var starSpends: [StarSpend]
    /// Banked skips and practice bonuses per child.
    public var wallets: [SkipWallet]
    /// Words each child skipped (or a parent added) to practise.
    public var practice: [PracticeWord]
    /// Trophies once unlocked stay unlocked, even if spending stars drops below the target later.
    public var trophyUnlocks: [TrophyUnlock]

    public init(
        children: [ChildProfile] = [], records: [ReadingRecord] = [], ledger: [LedgerEntry] = [],
        generatedStories: [Story] = [], settings: AppSettings = AppSettings(),
        starSpends: [StarSpend] = [], wallets: [SkipWallet] = [], practice: [PracticeWord] = [], trophyUnlocks: [TrophyUnlock] = []
    ) {
        self.starSpends = starSpends
        self.wallets = wallets
        self.practice = practice
        self.trophyUnlocks = trophyUnlocks
        schemaVersion = Self.currentSchema
        self.children = children
        self.records = records
        self.ledger = ledger
        self.generatedStories = generatedStories
        self.settings = settings
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion, children, records, ledger, generatedStories, settings, starSpends, wallets, practice, trophyUnlocks
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        children = try c.decodeIfPresent([ChildProfile].self, forKey: .children) ?? []
        records = try c.decodeIfPresent([ReadingRecord].self, forKey: .records) ?? []
        ledger = try c.decodeIfPresent([LedgerEntry].self, forKey: .ledger) ?? []
        generatedStories = try c.decodeIfPresent([Story].self, forKey: .generatedStories) ?? []
        settings = try c.decodeIfPresent(AppSettings.self, forKey: .settings) ?? AppSettings()
        starSpends = try c.decodeIfPresent([StarSpend].self, forKey: .starSpends) ?? []
        wallets = try c.decodeIfPresent([SkipWallet].self, forKey: .wallets) ?? []
        practice = try c.decodeIfPresent([PracticeWord].self, forKey: .practice) ?? []
        trophyUnlocks = try c.decodeIfPresent([TrophyUnlock].self, forKey: .trophyUnlocks) ?? []
        if schemaVersion < Self.currentSchema {
            // Version 1 files: keep every trophy the reader already has before stars become spendable.
            for child in children { Progression.syncTrophies(childID: child.id, data: &self) }
            schemaVersion = Self.currentSchema
        }
    }

    public func records(for childID: UUID) -> [ReadingRecord] {
        records.filter { $0.childID == childID }
    }

    public func ledger(for childID: UUID) -> [LedgerEntry] {
        ledger.filter { $0.childID == childID }
    }
}
