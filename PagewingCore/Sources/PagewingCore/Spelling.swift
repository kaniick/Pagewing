import Foundation

/// A fill-in-the-letters spelling puzzle, e.g. "t _ e" with tiles h, n, a.
public struct SpellPuzzle: Sendable, Hashable {
    /// The word's characters as shown (lowercased letters; apostrophes and hyphens stay fixed).
    public let letters: [Character]
    /// Indexes into `letters` the child fills, in reading order.
    public let blanks: [Int]
    /// Letter tiles to choose from: the missing letters plus a few look-alike distractors, shuffled.
    public let tiles: [Character]

    public var answer: [Character] { blanks.map { letters[$0] } }
    public var isFullSpelling: Bool { blanks.count == letters.filter(\.isLetter).count }

    /// True when `tile` belongs in blank number `slot`.
    public func fits(_ tile: Character, slot: Int) -> Bool {
        blanks.indices.contains(slot) && letters[blanks[slot]] == tile
    }

    /// "t _ e" for VoiceOver and logs.
    public var masked: String {
        letters.enumerated().map { blanks.contains($0.offset) ? "_" : String($0.element) }.joined(separator: " ")
    }
}

public enum Spelling {
    /// How many letters to blank: 1 for short words, more for long words and older readers,
    /// plus one more for each session already spelled right, so practice moves toward full spelling.
    public static func blankCount(letterCount: Int, level: Int, spellSuccesses: Int, maxBlanks: Int) -> Int {
        guard letterCount > 0 else { return 0 }
        var n: Int
        switch letterCount {
        case ...3: n = 1
        case 4...5: n = level >= 4 ? 2 : 1
        case 6...8: n = 2
        default: n = 3
        }
        if level >= 7 { n += 1 }
        n += max(0, spellSuccesses)
        return max(1, min(n, max(1, maxBlanks), letterCount))
    }

    public static func puzzle(word: String, level: Int, spellSuccesses: Int, maxBlanks: Int, seed: UInt64 = 0) -> SpellPuzzle {
        let letters = Array(word.lowercased().filter { $0.isLetter || $0 == "'" || $0 == "-" })
        let letterIdx = letters.indices.filter { letters[$0].isLetter }
        let n = blankCount(letterCount: letterIdx.count, level: level, spellSuccesses: spellSuccesses, maxBlanks: maxBlanks)
        var rng = SplitMix(seed: seed &+ UInt64(truncatingIfNeeded: word.hashValueStable))
        let scores = trickiness(letters)
        // Highest score first; ties broken by a seeded shuffle so repeat sessions vary a little.
        let order = letterIdx.map { ($0, scores[$0], rng.next()) }.sorted { a, b in
            a.1 != b.1 ? a.1 > b.1 : a.2 < b.2
        }.map(\.0)
        let blanks = Array(order.prefix(n)).sorted()
        var tiles = blanks.map { letters[$0] }
        let wanted = tiles.count + min(4, max(2, tiles.count + 1))
        for c in tiles where tiles.count < wanted {
            if let look = lookAlikes[c]?.first(where: { !tiles.contains($0) }) { tiles.append(look) }
        }
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz")
        while tiles.count < wanted {
            let c = alphabet[Int(rng.next() % 26)]
            if !tiles.contains(c) { tiles.append(c) }
        }
        tiles = tiles.map { ($0, rng.next()) }.sorted { $0.1 < $1.1 }.map(\.0)
        return SpellPuzzle(letters: letters, blanks: blanks, tiles: tiles)
    }

    static let digraphs: Set<String> = ["th", "sh", "ch", "wh", "ph", "ck", "ng", "gh", "qu", "wr", "kn", "gn", "mb"]
    static let vowelTeams: Set<String> = ["ai", "ay", "ea", "ee", "oa", "oo", "ou", "ow", "ie", "ei", "ue", "ui", "au", "aw", "oi", "oy", "ew", "ey"]
    static let vowels: Set<Character> = ["a", "e", "i", "o", "u"]
    static let lookAlikes: [Character: [Character]] = [
        "b": ["d", "p"], "d": ["b", "q"], "p": ["q", "b"], "q": ["p", "g"], "m": ["n", "w"], "n": ["m", "h"],
        "h": ["n", "k"], "e": ["a", "i"], "a": ["e", "o"], "i": ["e", "y"], "o": ["u", "a"], "u": ["o", "v"],
        "c": ["k", "s"], "k": ["c", "h"], "s": ["z", "c"], "z": ["s", "x"], "f": ["v", "t"], "v": ["f", "w"],
        "g": ["j", "q"], "j": ["g", "i"], "w": ["v", "m"], "y": ["i", "j"], "t": ["f", "l"], "l": ["i", "t"], "r": ["n", "w"], "x": ["z", "k"]
    ]

    /// How tricky each letter is to spell: digraph partners (the "h" in "the"), silent letters
    /// (k in knee, w in write, final magic e), vowel teams and double letters score highest; the first letter lowest.
    public static func trickiness(_ letters: [Character]) -> [Int] {
        var score = letters.map { vowels.contains($0) ? 3 : 1 }
        let n = letters.count
        var silentStart = false
        func pair(_ i: Int) -> String { i + 1 < n ? String([letters[i], letters[i + 1]]) : "" }
        for i in 0..<n {
            let p = pair(i)
            if digraphs.contains(p) {
                // The second letter is the one children leave out ("te" for "the", "nock" for "knock").
                let silentFirst = ["wr", "kn", "gn"].contains(p) && i == 0
                if silentFirst { silentStart = true }
                score[silentFirst ? i : i + 1] = max(score[silentFirst ? i : i + 1], 9)
            }
            if vowelTeams.contains(p) {
                score[i] = max(score[i], 7)
                score[i + 1] = max(score[i + 1], 7)
            }
            if i + 1 < n && letters[i] == letters[i + 1] && letters[i].isLetter { score[i + 1] = max(score[i + 1], 6) }
        }
        // Final silent "e" after a consonant (cake, bike), when the word has another vowel.
        if n >= 3, letters[n - 1] == "e", !vowels.contains(letters[n - 2]), letters.dropLast().contains(where: { vowels.contains($0) }) {
            score[n - 1] = max(score[n - 1], 8)
        }
        // Keep the first letter as an anchor, unless it's silent (k in knee, w in write).
        if n > 1 && !silentStart { score[0] = min(score[0], 0) }
        for i in 0..<n where !letters[i].isLetter { score[i] = -1 }
        return score
    }
}

/// Small deterministic generator so puzzles are stable for a given seed (and testable).
struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

extension String {
    /// A hash that's the same on every launch (Swift's `hashValue` is randomised per process).
    var hashValueStable: Int {
        var h: UInt64 = 1469598103934665603
        for b in utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return Int(truncatingIfNeeded: h)
    }
}
