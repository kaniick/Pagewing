import Foundation

/// The bundled stories, one JSON file per level in Stories/.
public enum StoryLibrary {
    public enum LoadError: Error, CustomStringConvertible {
        case missing(String)
        case decode(String, Error)
        public var description: String {
            switch self {
            case .missing(let f): "Missing story file \(f)"
            case .decode(let f, let e): "Couldn't read \(f): \(e)"
            }
        }
    }

    public static func loadBundled() throws -> [Story] {
        var stories: [Story] = []
        for level in 1...Level.count {
            let name = String(format: "level%02d", level)
            guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Stories")
                ?? Bundle.module.url(forResource: name, withExtension: "json") else {
                throw LoadError.missing(name + ".json")
            }
            do {
                let data = try Data(contentsOf: url)
                stories += try JSONDecoder().decode([Story].self, from: data)
            } catch {
                throw LoadError.decode(name + ".json", error)
            }
        }
        return stories
    }

    /// Bundled stories, or none if the bundle is damaged (the app shows an empty shelf rather than crashing).
    public static let bundled: [Story] = (try? loadBundled()) ?? []

    /// Stories a child sees: bundled ones up to their level plus approved stories written for them.
    public static func shelf(for child: ChildProfile, bundled: [Story], generated: [Story]) -> [Story] {
        let mine = generated.filter { $0.childID == child.id && $0.approved == true }
        return mine.sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
            + bundled.filter { $0.level <= child.level }.sorted { a, b in
                a.level != b.level ? a.level > b.level : a.title < b.title
            }
    }
}
