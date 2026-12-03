import Foundation

/// House rules for every story the app shows, bundled or AI-written.
///
/// - No pork in any form: this family doesn't eat it, so stories never mention it as food.
///   Gelatin-based sweets (marshmallows, gummies) are left out too because they're usually pork-based.
/// - Kid-safe: no gore, weapons, drugs, romance, scary or crude content.
public enum ContentFilter {
    /// Whole words (and phrases) that never appear in a story.
    public static let noPork: [String] = [
        "pork", "porky", "ham", "hams", "bacon", "pig", "pigs", "piglet", "piglets", "hog", "hogs", "swine", "boar",
        "lard", "sausage", "sausages", "pepperoni", "salami", "prosciutto", "pancetta", "chorizo",
        "bratwurst", "hot dog", "hot dogs", "hotdog", "hotdogs", "spam", "gammon", "jamon", "jambon", "pulled pork",
        "spare ribs", "pork chop", "crackling", "chicharron", "chicharrones", "gelatin", "gelatine", "marshmallow",
        "marshmallows", "gummy", "gummies", "jello", "mortadella", "bologna", "baloney", "trotters"
    ]

    /// Words that don't belong in a story for children.
    public static let notKidSafe: [String] = [
        "kill", "killed", "kills", "killing", "murder", "blood", "bloody", "gun", "guns", "rifle", "knife", "knives",
        "stab", "stabbed", "corpse", "dead body", "suicide", "drug", "drugs", "beer", "wine", "vodka", "whiskey",
        "alcohol", "drunk", "cigarette", "cigarettes", "vape", "kiss", "kissed", "kissing", "sexy", "sex", "damn",
        "hell", "stupid", "idiot", "shut up", "hate you", "die", "demon", "ghost", "zombie", "gamble", "gambling",
        "casino", "bomb", "war", "torture", "kidnap", "kidnapped"
    ]

    public struct Finding: Sendable, Hashable {
        public let word: String
        public let rule: String
    }

    /// Words that break a rule, matched as whole words so "hamster", "shame" and "hammer" are fine.
    public static func findings(in text: String) -> [Finding] {
        let words = text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'")).inverted)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'")) }
            .filter { !$0.isEmpty }
        let joined = " " + words.joined(separator: " ") + " "
        var result: [Finding] = []
        for w in noPork where joined.contains(" \(w) ") { result.append(Finding(word: w, rule: "no pork")) }
        for w in notKidSafe where joined.contains(" \(w) ") { result.append(Finding(word: w, rule: "kid-safe")) }
        return result
    }

    public static func findings(in story: Story) -> [Finding] {
        var all = story.title + " " + story.summary + " " + story.pages.joined(separator: " ")
        for q in story.questions { all += " " + q.prompt + " " + q.choices.joined(separator: " ") }
        return findings(in: all)
    }

    public static func isAcceptable(_ story: Story) -> Bool { findings(in: story).isEmpty }
}
