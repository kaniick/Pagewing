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

    public init(
        screenTimeEnabled: Bool = true, moneyEnabled: Bool = false,
        minutesPerLevel: [Int] = RewardSettings.defaultMinutes,
        centsPerLevel: [Int] = RewardSettings.defaultCents,
        firstTryBonusPercent: Int = 50, dailyMaxMinutes: Int = 60, dailyMaxCents: Int = 300,
        rewardRereads: Bool = false, currencyCode: String = "USD"
    ) {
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

    public init(
        id: UUID = UUID(), firstName: String, age: Int, level: Int? = nil, levelLocked: Bool = false,
        avatar: String = Avatar.all[0].emoji, interests: [String] = [], font: FontChoice = .lexend,
        textScale: Double = 1.0, rewards: RewardSettings = RewardSettings(), createdAt: Date = Date(),
        theme: ThemeID = .lagoon, ring: String = Ring.all[0].id, backdrop: String = Backdrop.all[0].id
    ) {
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
        case id, firstName, age, level, levelLocked, avatar, interests, font, textScale, rewards, createdAt, theme, ring, backdrop
    }

    // Fields added after v0.1 decode with defaults so existing family files keep working.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        firstName = try c.decode(String.self, forKey: .firstName)
        age = try c.decode(Int.self, forKey: .age)
        level = try c.decode(Int.self, forKey: .level)
        levelLocked = try c.decodeIfPresent(Bool.self, forKey: .levelLocked) ?? false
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

    public init(
        id: UUID = UUID(), childID: UUID, date: Date = Date(), kind: LedgerKind, minutes: Int = 0,
        cents: Int = 0, note: String = "", recordID: UUID? = nil
    ) {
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

    public init(storiesToLevelUp: Int = 4, allowTapToAdvance: Bool = false, ai: AIStorySettings = AIStorySettings()) {
        self.storiesToLevelUp = storiesToLevelUp
        self.allowTapToAdvance = allowTapToAdvance
        self.ai = ai
    }
}

public struct FamilyData: Codable, Sendable, Hashable {
    public static let currentSchema = 1

    public var schemaVersion: Int
    public var children: [ChildProfile]
    public var records: [ReadingRecord]
    public var ledger: [LedgerEntry]
    public var generatedStories: [Story]
    public var settings: AppSettings

    public init(
        children: [ChildProfile] = [], records: [ReadingRecord] = [], ledger: [LedgerEntry] = [],
        generatedStories: [Story] = [], settings: AppSettings = AppSettings()
    ) {
        schemaVersion = Self.currentSchema
        self.children = children
        self.records = records
        self.ledger = ledger
        self.generatedStories = generatedStories
        self.settings = settings
    }

    public func records(for childID: UUID) -> [ReadingRecord] {
        records.filter { $0.childID == childID }
    }

    public func ledger(for childID: UUID) -> [LedgerEntry] {
        ledger.filter { $0.childID == childID }
    }
}
