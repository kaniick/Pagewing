import Foundation

/// One readable word of a page, with the text shown on screen and the form used for matching.
public struct WordToken: Sendable, Hashable {
    /// The word as printed, punctuation included ("Hello," or "“Look!”").
    public let display: String
    /// Lowercased letters and digits only, numbers spelled out ("hello", "three").
    public let normalized: String
    /// Index of the paragraph on the page (pages split paragraphs at blank lines).
    public let paragraph: Int

    public init(display: String, normalized: String, paragraph: Int) {
        self.display = display
        self.normalized = normalized
        self.paragraph = paragraph
    }
}

public enum Tokenizer {
    /// Splits a page into words. Pieces with no letters or digits (a lone dash) attach to the word before.
    public static func tokens(in page: String) -> [WordToken] {
        var result: [WordToken] = []
        let paragraphs = page.components(separatedBy: "\n\n")
        for (p, paragraph) in paragraphs.enumerated() {
            for piece in paragraph.split(whereSeparator: { $0.isWhitespace }) {
                let display = String(piece)
                let norm = normalize(display)
                if norm.isEmpty {
                    if let last = result.popLast() {
                        result.append(WordToken(display: last.display + " " + display, normalized: last.normalized, paragraph: last.paragraph))
                    }
                    continue
                }
                result.append(WordToken(display: display, normalized: norm, paragraph: p))
            }
        }
        return result
    }

    /// Paragraph texts of a page, in order.
    public static func paragraphs(in page: String) -> [String] {
        page.components(separatedBy: "\n\n")
    }

    /// "Don't!" → "dont", "Well-known" → "wellknown", "3" → "three", "café" → "cafe".
    public static func normalize(_ word: String) -> String {
        let folded = word.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
        let kept = String(folded.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII }.map(Character.init))
        if let n = Int(kept), let spelled = NumberWords.spell(n) {
            return spelled
        }
        return kept
    }
}

enum NumberWords {
    static let ones = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
                       "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    static let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

    /// Spells 0…9999 the way a recogniser writes it back, without spaces ("twentyone").
    /// Four-digit years read as two pairs ("1969" → "nineteensixtynine").
    static func spell(_ n: Int) -> String? {
        guard n >= 0 && n < 10000 else { return nil }
        if n < 20 { return ones[n] }
        if n < 100 { return tens[n / 10] + (n % 10 == 0 ? "" : ones[n % 10]) }
        if n < 1000 {
            return ones[n / 100] + "hundred" + (n % 100 == 0 ? "" : spell(n % 100)!)
        }
        if (1100...2099).contains(n) && n % 100 != 0 && !(2000...2009).contains(n) {
            return spell(n / 100)! + (n % 100 < 10 ? "oh" + ones[n % 100] : spell(n % 100)!)
        }
        return ones[n / 1000] + "thousand" + (n % 1000 == 0 ? "" : spell(n % 1000)!)
    }
}
