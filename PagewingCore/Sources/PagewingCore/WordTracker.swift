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
    /// Heard words before a manual move ("I read it", Skip) are already used up; align only what comes after.
    private var heardOffset = 0
    private var lastHeardCount = 0
    /// Words where any spoken word counts: names, and words the child asked to hear.
    private var lenient: Set<Int> = []
    /// How forgiving matching and catching up are.
    public var leniency: Leniency
    /// Words credited because later words were clearly heard (not skipped, not a help).
    public private(set) var caughtUp: Set<Int> = []

    public init(tokens: [WordToken], names: [String] = [], leniency: Leniency = .strict) {
        self.tokens = tokens
        self.leniency = leniency
        let nameSet = Set(names.map(Tokenizer.normalize).filter { !$0.isEmpty })
        for (i, t) in tokens.enumerated() where nameSet.contains(t.normalized) {
            lenient.insert(i)
        }
    }

    public init(page: String, names: [String] = [], leniency: Leniency = .strict) {
        self.init(tokens: Tokenizer.tokens(in: page), names: names, leniency: leniency)
    }

    public var isComplete: Bool { cursor >= tokens.count }
    public var current: WordToken? { isComplete ? nil : tokens[cursor] }
    public var progress: Double { tokens.isEmpty ? 1 : Double(cursor) / Double(tokens.count) }

    /// Call when a new recognition session starts (after a restart or after Hear word).
    public mutating func beginSession() {
        sessionStart = cursor
        heardOffset = 0
        lastHeardCount = 0
    }

    /// After the child hears the current word, any word they say next counts for it.
    public mutating func markHeard() {
        if !isComplete { lenient.insert(cursor) }
    }

    /// Moves past the current word without speech (tap-to-advance mode).
    public mutating func advanceByTap() {
        if !isComplete { cursor += 1 }
        // Keep following the same recognition session from the new spot.
        sessionStart = cursor
        heardOffset = lastHeardCount
    }

    /// Aligns the session's whole transcript so far. Partial results get revised as the
    /// recogniser changes its mind, so this re-runs from the session start each time and
    /// never moves the cursor backwards. Returns true if the cursor moved.
    @discardableResult
    public mutating func update(transcript: [String]) -> Bool {
        let all = transcript.flatMap { $0.split(whereSeparator: { $0.isWhitespace }) }.map { Tokenizer.normalize(String($0)) }.filter { !$0.isEmpty }
        lastHeardCount = all.count
        let heard = Array(all.dropFirst(min(heardOffset, all.count)))
        let (reached, jumped) = align(heard, from: sessionStart)
        guard reached > cursor else { return false }
        caughtUp.formUnion(jumped.filter { $0 >= cursor })
        cursor = reached
        return true
    }

    @discardableResult
    public mutating func update(transcript: String) -> Bool {
        update(transcript: transcript.split(whereSeparator: { $0.isWhitespace }).map(String.init))
    }

    private func accepts(_ word: String, at c: Int) -> Bool {
        c < tokens.count && (lenient.contains(c) || Self.matches(word, tokens[c].normalized, leniency: leniency))
    }

    private func align(_ heard: [String], from start: Int) -> (Int, [Int]) {
        var c = start
        var i = 0
        var jumped: [Int] = []
        while i < heard.count && c < tokens.count {
            let word = heard[i]
            let expected = tokens[c].normalized
            if accepts(word, at: c) {
                c += 1
                i += 1
                continue
            }
            // "every one" heard for "everyone", "sun flower" for "sunflower".
            if i + 1 < heard.count, Self.matches(word + heard[i + 1], expected, leniency: leniency) {
                c += 1
                i += 2
                continue
            }
            // "twentyone" heard for "twenty one", "cannot" for "can not".
            if c + 1 < tokens.count, Self.matches(word, expected + tokens[c + 1].normalized, leniency: leniency) {
                c += 2
                i += 1
                continue
            }
            // Contractions read in full ("do not" for "don't") or the other way round.
            if i + 1 < heard.count, Contractions.expansions[expected]?.contains(word + heard[i + 1]) == true {
                c += 1
                i += 2
                continue
            }
            if c + 1 < tokens.count, Contractions.expansions[word]?.contains(expected + tokens[c + 1].normalized) == true {
                c += 2
                i += 1
                continue
            }
            // Catch up: a later word was clearly heard, so the reader is ahead of us. Credit the words between.
            if let gap = catchUp(heard, at: i, cursor: c) {
                jumped.append(contentsOf: c..<(c + gap))
                c += gap + 1
                i += 1
                continue
            }
            // Anything else (a repeat, "um", a misread word) is ignored and the cursor waits.
            i += 1
        }
        return (c, jumped)
    }

    /// How many words to jump over so `heard[i]` lines up with a later word, or nil to wait.
    private func catchUp(_ heard: [String], at i: Int, cursor c: Int) -> Int? {
        // Recognisers often drop "a", "the", "of": one short word may always slide, even in Strict.
        if Self.skippable.contains(tokens[c].normalized), accepts(heard[i], at: c + 1) { return 1 }
        guard leniency.maxGap > 0 else { return nil }
        for gap in 1...leniency.maxGap {
            let t = c + gap
            guard t < tokens.count else { return nil }
            guard accepts(heard[i], at: t) else { continue }
            let skipped = tokens[c..<t]
            let allSight = skipped.indices.allSatisfy { SightWords.all.contains(tokens[$0].normalized) || lenient.contains($0) }
            // The next heard word also lines up: two in a row is strong evidence.
            let confirmed = i + 1 < heard.count && accepts(heard[i + 1], at: t + 1)
            let target = tokens[t].normalized
            let distinctive = !SightWords.all.contains(target) && target.count >= 4
                && (heard[i] == target || Homophones.canonical(heard[i]) == Homophones.canonical(target))
            switch leniency {
            case .easy:
                if confirmed || allSight || (distinctive && gap <= 2) { return gap }
            case .normal:
                if confirmed || (allSight && distinctive) || (allSight && gap == 1) { return gap }
            case .strict:
                return nil
            }
        }
        return nil
    }

    static let skippable: Set<String> = ["a", "an", "the", "of", "to", "and", "in", "on", "at", "is", "it", "i", "as", "or", "by", "so", "up", "for", "with"]

    /// True if a recognised word counts as the expected word.
    public static func matches(_ heard: String, _ expected: String, leniency: Leniency = .strict) -> Bool {
        if heard == expected { return true }
        if heard.isEmpty || expected.isEmpty { return false }
        if Homophones.canonical(heard) == Homophones.canonical(expected) { return true }
        // Plurals and possessives: "dogs" for "dog's", "cat" for "cats".
        if heard + "s" == expected || expected + "s" == heard { return true }
        // Plural homophones: "bares" for "bears".
        if heard.count > 2, expected.count > 2, heard.hasSuffix("s"), expected.hasSuffix("s"),
           Homophones.canonical(String(heard.dropLast())) == Homophones.canonical(String(expected.dropLast())) {
            return true
        }
        let n = expected.count
        let allowed: Int
        switch leniency {
        case .strict:
            allowed = n <= 3 ? 0 : (n <= 7 ? 1 : 2)
        case .normal:
            allowed = n <= 2 ? 0 : (n <= 6 ? 1 : (n <= 9 ? 2 : 3))
        case .easy:
            allowed = n <= 2 ? 0 : (n <= 5 ? 1 : (n <= 8 ? 2 : 3))
        }
        let hk = Phonetic.key(heard), ek = Phonetic.key(expected)
        if leniency != .strict, !ek.isEmpty {
            // Same sounds, different spelling ("nite" for "night", "fone" for "phone").
            if hk == ek && abs(heard.count - n) <= 2 { return true }
            // Easy: one sound off on longer words ("elefant" → "elephant" already matches; "bigest" for "biggest").
            if leniency == .easy, ek.count >= 3, hk.first == ek.first,
               Levenshtein.distance(hk, ek, limit: 1) <= 1, abs(heard.count - n) <= 2 { return true }
        }
        guard allowed > 0, abs(heard.count - n) <= allowed else { return false }
        // Same first letter (or first sound) keeps "cat" from matching "hat".
        let sameStart = heard.first == expected.first || (leniency != .strict && !hk.isEmpty && hk.first == ek.first)
        guard sameStart else { return false }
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
