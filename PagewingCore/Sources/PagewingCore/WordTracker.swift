import Foundation

/// Follows a child reading a page aloud. Feed it the recogniser's running transcript and it
/// moves a cursor through the page's words, one word at a time, so skipping ahead is not
/// possible: a word only counts when the word before it has been read.
///
/// It forgives what speech recognisers get wrong with children: small mispronunciations,
/// homophones (to/two/too), spelled-out numbers, dropped short words (a, the), split or
/// joined compound words, and names it has never heard of.
public struct WordTracker: Sendable {
    public let tokens: [WordToken]
    /// Index of the next word to read. Equal to `tokens.count` when the page is done.
    public private(set) var cursor: Int = 0
    /// Where the current recognition session started; each session's transcript is aligned from here.
    private var sessionStart: Int = 0
    /// Words where any spoken word counts: names, and words the child asked to hear.
    private var lenient: Set<Int> = []

    public init(tokens: [WordToken], names: [String] = []) {
        self.tokens = tokens
        let nameSet = Set(names.map(Tokenizer.normalize).filter { !$0.isEmpty })
        for (i, t) in tokens.enumerated() where nameSet.contains(t.normalized) {
            lenient.insert(i)
        }
    }

    public init(page: String, names: [String] = []) {
        self.init(tokens: Tokenizer.tokens(in: page), names: names)
    }

    public var isComplete: Bool { cursor >= tokens.count }
    public var current: WordToken? { isComplete ? nil : tokens[cursor] }
    public var progress: Double { tokens.isEmpty ? 1 : Double(cursor) / Double(tokens.count) }

    /// Call when a new recognition session starts (after a restart or after Hear word).
    public mutating func beginSession() {
        sessionStart = cursor
    }

    /// After the child hears the current word, any word they say next counts for it.
    public mutating func markHeard() {
        if !isComplete { lenient.insert(cursor) }
    }

    /// Moves past the current word without speech (tap-to-advance mode).
    public mutating func advanceByTap() {
        if !isComplete { cursor += 1 }
    }

    /// Aligns the session's whole transcript so far. Partial results get revised as the
    /// recogniser changes its mind, so this re-runs from the session start each time and
    /// never moves the cursor backwards. Returns true if the cursor moved.
    @discardableResult
    public mutating func update(transcript: [String]) -> Bool {
        let heard = transcript.map(Tokenizer.normalize).filter { !$0.isEmpty }
        let reached = align(heard, from: sessionStart)
        guard reached > cursor else { return false }
        cursor = reached
        return true
    }

    @discardableResult
    public mutating func update(transcript: String) -> Bool {
        update(transcript: transcript.split(whereSeparator: { $0.isWhitespace }).map(String.init))
    }

    private func align(_ heard: [String], from start: Int) -> Int {
        var c = start
        var i = 0
        while i < heard.count && c < tokens.count {
            let word = heard[i]
            let expected = tokens[c].normalized
            if lenient.contains(c) || Self.matches(word, expected) {
                c += 1
                i += 1
                continue
            }
            // "every one" heard for "everyone", "sun flower" for "sunflower".
            if i + 1 < heard.count, Self.matches(word + heard[i + 1], expected) {
                c += 1
                i += 2
                continue
            }
            // "twentyone" heard for "twenty one", "cannot" for "can not".
            if c + 1 < tokens.count, Self.matches(word, expected + tokens[c + 1].normalized) {
                c += 2
                i += 1
                continue
            }
            // Recognisers often drop "a", "the", "of". Let one short word slide.
            if Self.skippable.contains(expected), c + 1 < tokens.count,
               lenient.contains(c + 1) || Self.matches(word, tokens[c + 1].normalized) {
                c += 2
                i += 1
                continue
            }
            // Anything else (a repeat, "um", a misread word) is ignored and the cursor waits.
            i += 1
        }
        return c
    }

    static let skippable: Set<String> = ["a", "an", "the", "of", "to", "and", "in", "on", "at", "is", "it", "i", "as", "or", "by", "so", "up", "for", "with"]

    public static func matches(_ heard: String, _ expected: String) -> Bool {
        if heard == expected { return true }
        if Homophones.canonical(heard) == Homophones.canonical(expected) { return true }
        // Plurals and possessives: "dogs" for "dog's", "cat" for "cats".
        if heard + "s" == expected || expected + "s" == heard { return true }
        // Plural homophones: "bares" for "bears".
        if heard.count > 2, expected.count > 2, heard.hasSuffix("s"), expected.hasSuffix("s"),
           Homophones.canonical(String(heard.dropLast())) == Homophones.canonical(String(expected.dropLast())) {
            return true
        }
        let allowed: Int
        switch expected.count {
        case 0...3: allowed = 0
        case 4...7: allowed = 1
        default: allowed = 2
        }
        guard allowed > 0, abs(heard.count - expected.count) <= allowed else { return false }
        // Same first letter keeps "cat" from matching "hat"-style swaps on longer words too.
        guard heard.first == expected.first else { return false }
        return Levenshtein.distance(heard, expected, limit: allowed) <= allowed
    }
}

enum Homophones {
    static let groups: [[String]] = [
        ["to", "two", "too"], ["there", "their", "theyre"], ["for", "four", "fore"], ["right", "write"],
        ["see", "sea"], ["by", "buy", "bye"], ["no", "know"], ["new", "knew"], ["one", "won"], ["eight", "ate"],
        ["hear", "here"], ["red", "read"], ["blue", "blew"], ["sun", "son"], ["flower", "flour"], ["night", "knight"],
        ["tail", "tale"], ["deer", "dear"], ["sail", "sale"], ["pair", "pear", "pare"], ["be", "bee"], ["i", "eye"],
        ["its", "it's"], ["your", "youre"], ["whose", "whos"], ["wood", "would"], ["hole", "whole"], ["road", "rode"],
        ["meet", "meat"], ["week", "weak"], ["way", "weigh"], ["wait", "weight"], ["plane", "plain"], ["peace", "piece"],
        ["mail", "male"], ["hour", "our"], ["knot", "not"], ["nose", "knows"], ["sent", "cent", "scent"], ["so", "sew", "sow"],
        ["where", "wear"], ["which", "witch"], ["weather", "whether"], ["threw", "through"], ["main", "mane"],
        ["ok", "okay"], ["mr", "mister"], ["mrs", "missus"], ["dr", "doctor"], ["grey", "gray"], ["colour", "color"],
        ["favourite", "favorite"], ["mum", "mom"], ["oh", "o"], ["hi", "high"], ["bear", "bare"], ["hare", "hair"],
        ["stair", "stare"], ["tide", "tied"], ["rain", "reign", "rein"], ["flew", "flu"], ["fair", "fare"]
    ]

    static let map: [String: String] = {
        var m: [String: String] = [:]
        for g in groups {
            for w in g { m[Tokenizer.normalize(w)] = g[0] }
        }
        return m
    }()

    static func canonical(_ w: String) -> String { map[w] ?? w }
}

enum Levenshtein {
    /// Edit distance, giving up early once it is over `limit`.
    static func distance(_ a: String, _ b: String, limit: Int) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            var rowMin = cur[0]
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
                rowMin = min(rowMin, cur[j])
            }
            if rowMin > limit { return rowMin }
            swap(&prev, &cur)
        }
        return prev[b.count]
    }
}
