import Foundation

/// Twelve reading levels for ages 4 to 16, named after birds as the reader learns to fly.
public struct Level: Sendable, Hashable, Identifiable {
    public let number: Int
    public let name: String
    public let emoji: String
    public let ages: ClosedRange<Int>
    /// Rough guide for story length, used by the library tests and the AI generator.
    public let pageCount: ClosedRange<Int>
    public let wordsPerPage: ClosedRange<Int>
    public let questionCount: Int
    public let guidance: String

    public var id: Int { number }
    public var title: String { "Level \(number) · \(name)" }
    public var ageLabel: String { ages.lowerBound == ages.upperBound ? "age \(ages.lowerBound)" : "ages \(ages.lowerBound)–\(ages.upperBound)" }

    public static let count = 12

    public static let all: [Level] = [
        Level(number: 1, name: "Hatchling", emoji: "🐣", ages: 4...5, pageCount: 3...6, wordsPerPage: 2...14, questionCount: 2,
              guidance: "Very short sentences of 3 to 8 words. Simple one-syllable words and common sight words (the, a, is, can, see, my). One idea per page. Repetition is good."),
        Level(number: 2, name: "Nestling", emoji: "🐥", ages: 5...5, pageCount: 4...6, wordsPerPage: 5...22, questionCount: 2,
              guidance: "Short sentences, mostly one-syllable words with a few two-syllable words. One or two sentences per page. A simple problem and a happy ending."),
        Level(number: 3, name: "Fledgling", emoji: "🐤", ages: 5...6, pageCount: 4...6, wordsPerPage: 8...32, questionCount: 2,
              guidance: "Two or three short sentences per page. Simple past tense, a little dialogue, everyday words."),
        Level(number: 4, name: "Sparrow", emoji: "🐦", ages: 6...7, pageCount: 4...6, wordsPerPage: 15...48, questionCount: 3,
              guidance: "Three or four sentences per page. Dialogue with said and asked. Some two-syllable words. A clear beginning, middle and end."),
        Level(number: 5, name: "Robin", emoji: "🐦‍⬛", ages: 7...7, pageCount: 4...6, wordsPerPage: 20...65, questionCount: 3,
              guidance: "Short paragraphs. Varied sentence starts, simple feelings words, a small problem the character solves."),
        Level(number: 6, name: "Bluebird", emoji: "🪽", ages: 8...8, pageCount: 4...6, wordsPerPage: 28...85, questionCount: 3,
              guidance: "Paragraphs with descriptive words, some three-syllable words, a sequence of events and a lesson learned."),
        Level(number: 7, name: "Kestrel", emoji: "🪶", ages: 9...9, pageCount: 4...6, wordsPerPage: 25...105, questionCount: 3,
              guidance: "Chapter-book style. Richer vocabulary explained by context, short nonfiction facts welcome."),
        Level(number: 8, name: "Falcon", emoji: "⚡️", ages: 10...10, pageCount: 4...6, wordsPerPage: 30...125, questionCount: 3,
              guidance: "Longer paragraphs, multiple characters, cause and effect, some figurative language."),
        Level(number: 9, name: "Heron", emoji: "🦩", ages: 11...11, pageCount: 4...6, wordsPerPage: 35...140, questionCount: 4,
              guidance: "Middle-grade prose. Mix of narrative and informational text, inference questions."),
        Level(number: 10, name: "Osprey", emoji: "🌊", ages: 12...13, pageCount: 4...6, wordsPerPage: 40...160, questionCount: 4,
              guidance: "Short chapters and nonfiction articles. Academic vocabulary, multiple viewpoints, author's purpose."),
        Level(number: 11, name: "Albatross", emoji: "🕊️", ages: 14...15, pageCount: 4...6, wordsPerPage: 45...180, questionCount: 4,
              guidance: "Young-adult level prose and nonfiction essays. Complex sentences, evidence and argument, theme."),
        Level(number: 12, name: "Eagle", emoji: "🦅", ages: 15...16, pageCount: 4...6, wordsPerPage: 50...200, questionCount: 4,
              guidance: "Advanced nonfiction and literary chapters. Technical and abstract vocabulary, nuance, critical-thinking questions.")
    ]

    public static func number(_ n: Int) -> Level {
        all[min(max(n, 1), count) - 1]
    }

    /// A starting level for a child's age. Parents can change it any time.
    public static func suggested(forAge age: Int) -> Int {
        all.first { $0.ages.contains(age) }?.number ?? (age < 4 ? 1 : count)
    }
}
