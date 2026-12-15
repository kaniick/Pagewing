import Foundation
import PagewingCore

/// Screenshot mode for the simulator: `-PWScreen library|reading|quiz|complete|trophies|avatar|parent|profiles|night|skip|trade|practice|skipsettings|spell|spelldone|spellsettings|listening|listensettings|screentime|screentimeledger|screentimetoast|familysync|familysyncjoined|invite|welcome|join`.
/// Uses a throwaway family file in the temp folder, never the real one. Debug builds only.
enum DemoMode {
    enum Screen: String { case library, reading, quiz, complete, trophies, avatar, parent, profiles, night, skip, trade, practice, skipsettings, spell, spelldone, spellsettings, listening, listensettings, screentime, screentimeledger, screentimetoast, familysync, familysyncjoined, invite, welcome, join }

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
        // Screen time given by hand (already celebrated), and one new gift for the celebration screenshot.
        let twoDaysAgo = cal.date(byAdding: .day, value: -2, to: now) ?? now
        let yesterday = cal.date(byAdding: .day, value: -1, to: now) ?? now
        ScreenTime.give(minutes: 10, to: ava.id, note: "Chores", givenBy: "Dad", data: &data, now: twoDaysAgo)
        ScreenTime.deduct(minutes: 5, from: ava.id, note: "Left toys out", givenBy: "Mom", data: &data, now: yesterday)
        ScreenTime.markUsed(minutes: 15, by: ava.id, note: "Movie night", data: &data, now: yesterday.addingTimeInterval(3600))
        ScreenTime.markGiftsSeen(childID: ava.id, data: &data)
        if screen == .screentimetoast || screen == .screentimeledger {
            ScreenTime.give(minutes: 15, to: ava.id, note: "Great reading week", givenBy: "Mom", data: &data, now: now.addingTimeInterval(-600))
        }
        data.settings.lastGiver = "Mom"

        // Skips and practice: one earlier star trade (at level 2) and a few practice words.
        let threeDaysAgo = cal.date(byAdding: .day, value: -3, to: now) ?? now
        data.starSpends.append(StarSpend(childID: ava.id, date: threeDaysAgo, stars: 15, skips: 3, level: 2))
        data.setWallet(SkipWallet(childID: ava.id, bankedSkips: screen == .trade ? 0 : 3))
        // (word, sentence, story, skips, said, spelled)
        let practice: [(String, String, String, Int, Int, Int)] = [
            ("the", "The cat sat on the mat.", "The Cat Nap", 2, 2, 0),
            ("enormous", "The enormous dog barked at the gate.", "Big Dog, Little Dog", 3, 1, 0),
            ("through", "The wind blew through the trees.", "The Windy Day", 2, 2, 1),
            ("castle", "Max built a castle out of boxes.", "Max Builds a Fort", 2, 1, 1),
            ("because", "She smiled because the sun came out.", "Rainy Day Puddles", 1, 0, 0),
            ("giant", "A giant snail sat on the path.", "The Snail Race", 2, 3, 3)
        ]
        for (i, p) in practice.enumerated() {
            var w = PracticeWord(childID: ava.id, word: p.0, display: p.0, sentence: p.1, storyTitle: p.2, skipCount: p.3,
                                 date: cal.date(byAdding: .day, value: -i, to: now) ?? now)
            w.successSessions = (0..<p.4).map { _ in UUID() }
            w.successDates = (0..<p.4).map { cal.date(byAdding: .day, value: -$0, to: now) ?? now }
            w.spellSessions = (0..<p.5).map { _ in UUID() }
            w.spellDates = (0..<p.5).map { cal.date(byAdding: .day, value: -$0, to: now) ?? now }
            if p.4 >= PracticeWord.sessionsToMaster && p.5 >= PracticeWord.sessionsToMaster { w.masteredAt = now }
            data.practice.append(w)
        }
        var added = PracticeWord(childID: ava.id, word: "laugh", display: "laugh", date: now, addedByParent: true)
        added.successSessions = []
        data.practice.append(added)
        Progression.syncTrophies(childID: ava.id, data: &data)
        Progression.syncTrophies(childID: leo.id, data: &data)
        try? store.save(data)
        let model = AppModel(store: store)
        switch screen {
        case .familysync, .invite:
            model.sync.showDemo(role: .owner, rows: [
                .init(id: "1", name: "Sam Parker", detail: "Joined", joined: true, participant: nil)
            ])
        case .familysyncjoined:
            model.sync.showDemo(role: .participant, rows: [])
        case .join, .welcome:
            model.sync.showDemo(role: .owner, rows: [])
            model.sync.demoSignedOut()
        default:
            break
        }
        return model
    }

    /// The level 3 story Ava reads in the reading, quiz and completion screenshots.
    @MainActor
    static func readerStory(in model: AppModel) -> Story? {
        let read = Set(model.data.records.map(\.storyID))
        return model.bundled.filter { $0.level == readerStoryLevel && !read.contains($0.id) }.sorted { $0.title < $1.title }.first
    }
}
