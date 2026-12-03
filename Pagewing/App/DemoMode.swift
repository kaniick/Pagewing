import Foundation
import PagewingCore

/// Screenshot mode for the simulator: `-PWScreen library|reading|quiz|complete|trophies|avatar|parent|profiles|night`.
/// Uses a throwaway family file in the temp folder, never the real one. Debug builds only.
enum DemoMode {
    enum Screen: String { case library, reading, quiz, complete, trophies, avatar, parent, profiles, night }

    static var screen: Screen? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "PWScreen").flatMap(Screen.init(rawValue:))
        #else
        nil
        #endif
    }

    static let readerStoryLevel = 3

    @MainActor
    static func makeModel() -> AppModel {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pagewing-demo-\(UUID().uuidString).json")
        let store = FamilyStore(url: url)
        var data = FamilyData()
        var ava = ChildProfile(firstName: "Ava", age: 6, avatar: "🦉")
        ava.level = 3
        ava.font = .lexend
        ava.ring = "ocean"
        ava.backdrop = "sky"
        ava.rewards.screenTimeEnabled = true
        ava.rewards.moneyEnabled = true
        var leo = ChildProfile(firstName: "Leo", age: 10, avatar: "🦊")
        leo.level = 8
        leo.theme = .night
        leo.ring = "sunny"
        leo.backdrop = "space"
        if screen == .night { ava.theme = .night }
        data.children = [ava, leo]

        let stories = StoryLibrary.bundled
        let cal = Calendar.current
        let now = Date()
        // Ava has read most of levels 1–2 and two level 3 stories over the last few days.
        let avaReads = stories.filter { $0.level <= 2 }.prefix(10) + stories.filter { $0.level == 3 }.sorted { $0.title < $1.title }.prefix(2)
        for (i, story) in avaReads.enumerated() {
            let day = cal.date(byAdding: .day, value: -min(i, 3), to: now) ?? now
            let q = story.questions.count
            let first = i % 4 == 1 ? max(q - 1, 0) : q
            _ = Completion.finish(story: story, childID: ava.id, data: &data, questionCount: q, firstTryCorrect: first,
                                  hearWordCount: i % 3, durationSeconds: 90 + i * 10, now: day)
        }
        data.children[0].level = 3
        for (i, story) in stories.filter({ (5...8).contains($0.level) }).prefix(9).enumerated() {
            let day = cal.date(byAdding: .day, value: -min(i, 5), to: now) ?? now
            _ = Completion.finish(story: story, childID: leo.id, data: &data, questionCount: story.questions.count,
                                  firstTryCorrect: story.questions.count, hearWordCount: 1, durationSeconds: 240, now: day)
        }
        if let i = data.children.firstIndex(where: { $0.id == leo.id }) { data.children[i].level = 8 }
        data.ledger.append(LedgerEntry(childID: ava.id, kind: .granted, minutes: -20, note: "Saturday cartoons"))
        try? store.save(data)
        return AppModel(store: store)
    }

    /// The level 3 story Ava reads in the reading, quiz and completion screenshots.
    @MainActor
    static func readerStory(in model: AppModel) -> Story? {
        let read = Set(model.data.records.map(\.storyID))
        return model.bundled.filter { $0.level == readerStoryLevel && !read.contains($0.id) }.sorted { $0.title < $1.title }.first
    }
}
