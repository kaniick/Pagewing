import Foundation

/// How forgiving the read-along is. Picked per child by a parent; `nil` on the profile means automatic.
public enum Leniency: String, Codable, CaseIterable, Sendable {
    case easy, normal, strict

    public var label: String {
        switch self {
        case .easy: "Easy"
        case .normal: "Normal"
        case .strict: "Strict"
        }
    }

    public var summary: String {
        switch self {
        case .easy: "Accepts close sounds, catches up when a few small words are missed, and gently moves on after a few seconds of trying."
        case .normal: "Accepts small slips and catches up over one or two missed words. Moves on after longer trying."
        case .strict: "Each word must be heard clearly, in order. Never moves on by itself."
        }
    }

    /// Automatic choice: Easy for early readers (levels 1–6, about ages 4–9), Normal after that.
    public static func automatic(forLevel level: Int) -> Leniency { level <= 6 ? .easy : .normal }

    /// Words the reader may jump over when later words are clearly heard.
    var maxGap: Int {
        switch self {
        case .easy: 3
        case .normal: 2
        case .strict: 0
        }
    }

    /// Seconds of trying (with voice heard) before the current word is credited automatically. nil = never.
    public var autoAdvanceSeconds: Double? {
        switch self {
        case .easy: 6
        case .normal: 10
        case .strict: nil
        }
    }

    /// Seconds of trying before the free "I read it" button appears.
    public var iReadItAfterSeconds: Double {
        switch self {
        case .easy: 2.5
        case .normal: 4
        case .strict: 6
        }
    }
}

public extension ChildProfile {
    var effectiveLeniency: Leniency { readingLeniency ?? .automatic(forLevel: level) }
}

/// A rough sound-alike key (a simplified Metaphone): "phone" and "fone" → "FN", "night" and "nite" → "NT".
/// Used so a recogniser's near-miss spelling of the right sound still counts.
public enum Phonetic {
    public static func key(_ word: String) -> String {
        var w = Array(word.lowercased().filter { $0.isLetter })
        guard !w.isEmpty else { return "" }
        // Silent starts.
        let start = String(w.prefix(2))
        if ["kn", "gn", "pn", "wr", "ps"].contains(start) { w.removeFirst() }
        if w.first == "x" { w[0] = "s" }
        if start == "wh" { w.remove(at: 1) }
        var out: [Character] = []
        func push(_ c: Character) { if out.last != c { out.append(c) } }
        let vowels: Set<Character> = ["a", "e", "i", "o", "u"]
        var i = 0
        while i < w.count {
            let c = w[i]
            let next: Character? = i + 1 < w.count ? w[i + 1] : nil
            let prev: Character? = i > 0 ? w[i - 1] : nil
            if c == prev && c != "c" { i += 1; continue }
            switch c {
            case "a", "e", "i", "o", "u":
                if i == 0 { push("A") }   // keep a leading vowel sound, drop the rest
            case "b":
                if !(prev == "m" && next == nil) { push("P") }
            case "c":
                if next == "h" { push("X"); i += 1 }
                else if let n = next, "iey".contains(n) { push("S") }
                else { push("K") }
            case "d":
                if next == "g", i + 2 < w.count, "iey".contains(w[i + 2]) { push("J"); i += 1 } else { push("T") }
            case "g":
                if next == "h" {
                    // "gh": silent in night/though, f in laugh/rough.
                    if i + 2 >= w.count, let p = prev, p == "u", i >= 2, "oa".contains(w[i - 2]) { push("F") }
                    i += 1
                } else if next == "n" && (i + 2 == w.count || (i + 3 == w.count && w[i + 2] == "s")) {
                    // silent g in sign/signs
                } else if let n = next, "iey".contains(n) { push("J") }
                else { push("K") }
            case "h":
                if let n = next, vowels.contains(n), !(prev.map { "csptg".contains($0) } ?? false) { push("H") }
            case "k":
                if prev != "c" { push("K") }
            case "p":
                if next == "h" { push("F"); i += 1 } else { push("P") }
            case "q": push("K")
            case "s":
                if next == "h" { push("X"); i += 1 }
                else if next == "c", i + 2 < w.count, w[i + 2] == "h" { push("S"); push("K"); i += 2 }
                else { push("S") }
            case "t":
                if next == "h" { push("0"); i += 1 }
                else if next == "c", i + 2 < w.count, w[i + 2] == "h" { /* "tch" → ch */ }
                else { push("T") }
            case "v": push("F")
            case "w", "y":
                if let n = next, vowels.contains(n) { push(c == "w" ? "W" : "Y") }
            case "x": push("K"); push("S")
            case "z": push("S")
            case "f", "j", "l", "m", "n", "r": push(Character(c.uppercased()))
            default: break
            }
            i += 1
        }
        return String(out)
    }
}

/// Contractions a child may read in full ("do not" for "don't"), keyed by the normalised form.
enum Contractions {
    static let expansions: [String: [String]] = [
        "dont": ["donot"], "cant": ["cannot"], "wont": ["willnot"], "isnt": ["isnot"], "arent": ["arenot"],
        "wasnt": ["wasnot"], "werent": ["werenot"], "didnt": ["didnot"], "doesnt": ["doesnot"], "hasnt": ["hasnot"],
        "havent": ["havenot"], "couldnt": ["couldnot"], "wouldnt": ["wouldnot"], "shouldnt": ["shouldnot"],
        "im": ["iam"], "ive": ["ihave"], "ill": ["iwill"], "id": ["iwould", "ihad"], "youre": ["youare"], "youll": ["youwill"],
        "youve": ["youhave"], "theyre": ["theyare"], "theyll": ["theywill"], "theyve": ["theyhave"], "weve": ["wehave"],
        "hes": ["heis", "hehas"], "shes": ["sheis", "shehas"], "its": ["itis", "ithas"], "thats": ["thatis"],
        "whats": ["whatis"], "theres": ["thereis"], "heres": ["hereis"], "wheres": ["whereis"], "whos": ["whois"],
        "lets": ["letus"], "itll": ["itwill"], "thatll": ["thatwill"], "aint": ["isnot", "amnot"], "yall": ["youall"]
    ]
}

/// Common sight words: short, frequent words recognisers often drop or garble. Missing one never blocks reading.
enum SightWords {
    static let all: Set<String> = [
        "a", "an", "the", "of", "to", "and", "in", "on", "at", "is", "it", "i", "as", "or", "by", "so", "up", "for", "with",
        "be", "he", "she", "we", "me", "my", "you", "was", "are", "his", "her", "him", "they", "them", "that", "this", "but",
        "had", "has", "have", "not", "do", "did", "go", "no", "yes", "all", "can", "its", "our", "out", "too", "from", "into",
        "if", "am", "us", "said", "were", "what", "when", "then", "there", "their", "who", "will", "would", "your", "oh"
    ]
}
