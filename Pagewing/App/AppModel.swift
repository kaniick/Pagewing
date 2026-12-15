import Foundation
import Observation
import PagewingCore

/// The family's data and everything the screens do with it. Saved to one file on this device.
@MainActor
@Observable
final class AppModel {
    private(set) var data: FamilyData
    let bundled: [Story]
    var lastSaveError: String?

    @ObservationIgnored private let store: FamilyStore
    /// Family sync through iCloud. Off for tests and screenshot mode (sync: false).
    @ObservationIgnored private(set) var sync: FamilySyncController!

    init(store: FamilyStore = FamilyStore(url: FamilyStore.defaultURL()), bundled: [Story] = StoryLibrary.bundled, sync: Bool = false) {
        // Set before loading: per-device wallet counters are booked to this id.
        DeviceIdentity.current = FamilySyncController.deviceID()
        self.store = store
        self.bundled = bundled
        self.data = store.load()
        self.sync = FamilySyncController(model: self, enabled: sync)
    }

    private func save() {
        do {
            try store.save(data)
            lastSaveError = nil
        } catch {
            lastSaveError = error.localizedDescription
        }
        sync?.localDataChanged()
    }

    /// Replaces the whole family (changes fetched from iCloud, or joining a family) and saves it.
    func replaceAll(with newData: FamilyData, fromSync: Bool) {
        data = newData
        do {
            try store.save(data)
            lastSaveError = nil
        } catch {
            lastSaveError = error.localizedDescription
        }
        if !fromSync { sync?.localDataChanged() }
    }

    // MARK: Children

    var children: [ChildProfile] { data.children }

    func child(_ id: UUID) -> ChildProfile? { data.children.first { $0.id == id } }

    func upsert(_ child: ChildProfile) {
        var c = child
        c.firstName = c.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        c.level = min(max(c.level, 1), Level.count)
        if let i = data.children.firstIndex(where: { $0.id == c.id }) {
            data.children[i] = c
        } else {
            data.children.append(c)
        }
        save()
    }

    func remove(childID: UUID) {
        data.children.removeAll { $0.id == childID }
        data.records.removeAll { $0.childID == childID }
        data.ledger.removeAll { $0.childID == childID }
        data.generatedStories.removeAll { $0.childID == childID }
        data.starSpends.removeAll { $0.childID == childID }
        data.wallets.removeAll { $0.childID == childID }
        data.practice.removeAll { $0.childID == childID }
        data.trophyUnlocks.removeAll { $0.childID == childID }
        save()
    }

    func setAvatar(_ emoji: String, for childID: UUID) {
        edit(childID) { $0.avatar = emoji }
    }

    func setRing(_ id: String, for childID: UUID) {
        edit(childID) { $0.ring = id }
    }

    func setBackdrop(_ id: String, for childID: UUID) {
        edit(childID) { $0.backdrop = id }
    }

    /// Reader look choices a child may change without the parent PIN: theme, font and text size.
    func setReadingLook(theme: ThemeID? = nil, font: FontChoice? = nil, textScale: Double? = nil, for childID: UUID) {
        edit(childID) { c in
            if let theme { c.theme = theme }
            if let font { c.font = font }
            if let textScale { c.textScale = min(max(textScale, 0.8), 1.5) }
        }
    }

    private func edit(_ childID: UUID, _ change: (inout ChildProfile) -> Void) {
        guard let i = data.children.firstIndex(where: { $0.id == childID }) else { return }
        change(&data.children[i])
        save()
    }

    func theme(for childID: UUID?) -> PWTheme {
        guard let childID, let c = child(childID) else { return .lagoon }
        return .named(c.theme)
    }

    /// The next story to suggest after finishing one: unread stories at the child's level first.
    func nextStory(after story: Story, for child: ChildProfile) -> Story? {
        let shelf = shelf(for: child).filter { $0.id != story.id }
        let read = Set(data.records.filter { $0.childID == child.id }.map(\.storyID))
        return shelf.first { !read.contains($0.id) && $0.level == child.level }
            ?? shelf.first { !read.contains($0.id) }
            ?? shelf.first
    }

    func isRead(storyID: String, childID: UUID) -> Bool {
        data.records.contains { $0.childID == childID && $0.storyID == storyID }
    }

    // MARK: Reading

    func shelf(for child: ChildProfile) -> [Story] {
        StoryLibrary.shelf(for: child, bundled: bundled, generated: data.generatedStories)
    }

    func stats(for child: ChildProfile) -> ReaderStats {
        Progression.stats(for: child, in: data)
    }

    func bestStars(storyID: String, childID: UUID) -> Int? {
        data.records.filter { $0.childID == childID && $0.storyID == storyID }.map(\.stars).max()
    }

    func levelProgress(for child: ChildProfile) -> LevelProgress {
        Progression.levelProgress(child: child, data: data)
    }

    /// Trophy ids the child has, including ones kept after spending stars.
    func trophies(for child: ChildProfile) -> Set<String> {
        Progression.trophies(for: child, in: data)
    }

    // MARK: Skips and practice

    func skipBudget(childID: UUID, freeUsed: Int) -> SkipBudget {
        guard let c = child(childID) else { return SkipBudget(freeLeft: 0, banked: 0) }
        return Skips.budget(settings: c.rewards, freeUsedThisStory: freeUsed, banked: data.wallet(for: childID).bankedSkips)
    }

    /// Uses a free skip for this story, else a banked one. False when none are left.
    func useSkip(childID: UUID, freeUsed: inout Int) -> Bool {
        let ok = Skips.use(childID: childID, freeUsed: &freeUsed, data: &data)
        if ok { save() }
        return ok
    }

    func canBuySkips(childID: UUID) -> Skips.BuyResult { Skips.canBuy(childID: childID, data: data) }

    @discardableResult
    func buySkips(childID: UUID) -> Skips.BuyResult {
        let r = Skips.buy(childID: childID, data: &data)
        save()
        return r
    }

    func wallet(for childID: UUID) -> SkipWallet { data.wallet(for: childID) }

    func starSpends(for childID: UUID) -> [StarSpend] { data.starSpends.filter { $0.childID == childID }.sorted { $0.date > $1.date } }

    func recordSkips(_ words: [SkippedWord], story: Story, childID: UUID) {
        guard !words.isEmpty else { return }
        Practice.record(words, story: story, childID: childID, data: &data)
        save()
    }

    func practiceList(for childID: UUID) -> [PracticeWord] { Practice.list(for: childID, data: data) }

    @discardableResult
    func practiceSuccess(wordID: UUID, session: UUID) -> Practice.Outcome {
        let r = Practice.success(wordID: wordID, session: session, data: &data)
        save()
        return r
    }

    @discardableResult
    func practiceSpelled(wordID: UUID, session: UUID) -> Practice.Outcome {
        let r = Practice.spelled(wordID: wordID, session: session, data: &data)
        save()
        return r
    }

    /// Read-along settings. Pass `.some(nil)` for leniency to go back to automatic.
    func setListening(leniency: Leniency?? = nil, showIReadIt: Bool? = nil, for childID: UUID) {
        edit(childID) { c in
            if let leniency { c.readingLeniency = leniency }
            if let showIReadIt { c.showIReadIt = showIReadIt }
        }
    }

    func setSpelling(enabled: Bool? = nil, maxBlanks: Int? = nil, for childID: UUID) {
        edit(childID) { c in
            if let enabled { c.spellingEnabled = enabled }
            if let maxBlanks { c.maxSpellingBlanks = min(max(maxBlanks, 1), 10) }
        }
    }

    @discardableResult
    func addPracticeWord(_ text: String, childID: UUID) -> Bool {
        let ok = Practice.add(text, childID: childID, data: &data)
        if ok { save() }
        return ok
    }

    func deletePracticeWord(_ id: UUID) {
        data.practice.removeAll { $0.id == id }
        save()
    }

    func clearPractice(childID: UUID) {
        data.practice.removeAll { $0.childID == childID }
        save()
    }

    func updateRewards(_ rewards: RewardSettings, for childID: UUID) {
        edit(childID) { $0.rewards = rewards }
    }

    func finish(story: Story, childID: UUID, questionCount: Int, firstTryCorrect: Int, hearWordCount: Int, durationSeconds: Int) -> CompletionResult? {
        let result = Completion.finish(story: story, childID: childID, data: &data, questionCount: questionCount,
                                       firstTryCorrect: firstTryCorrect, hearWordCount: hearWordCount,
                                       durationSeconds: durationSeconds)
        save()
        return result
    }

    func records(for childID: UUID) -> [ReadingRecord] {
        data.records(for: childID).sorted { $0.date > $1.date }
    }

    // MARK: Rewards

    func balance(for childID: UUID) -> Balance {
        RewardEngine.balance(ledger: data.ledger, childID: childID)
    }

    func ledger(for childID: UUID) -> [LedgerEntry] {
        // Newest first. Saved dates only keep whole seconds, so entries from the same second tie;
        // the one added later comes first.
        data.ledger.enumerated().filter { $0.element.childID == childID }
            .sorted { $0.element.date != $1.element.date ? $0.element.date > $1.element.date : $0.offset > $1.offset }
            .map(\.element)
    }

    // MARK: Screen time by hand (parent area). Never touches stars, XP, levels or trophies.

    var lastGiver: String { data.settings.lastGiver ?? "Grown-up" }

    @discardableResult
    func giveScreenTime(minutes: Int, to childID: UUID, note: String = "", givenBy: String) -> LedgerEntry? {
        let e = ScreenTime.give(minutes: minutes, to: childID, note: note, givenBy: givenBy, data: &data)
        if e != nil { data.settings.lastGiver = givenBy; save() }
        return e
    }

    @discardableResult
    func deductScreenTime(minutes: Int, from childID: UUID, note: String = "", givenBy: String? = nil) -> Int {
        let n = ScreenTime.deduct(minutes: minutes, from: childID, note: note, givenBy: givenBy, data: &data)
        if n > 0 { save() }
        return n
    }

    /// The child used screen time (keeps the balance accurate). Clamped to what's available.
    @discardableResult
    func markScreenTimeUsed(minutes: Int, by childID: UUID, note: String = "") -> Int {
        let n = ScreenTime.markUsed(minutes: minutes, by: childID, note: note, data: &data)
        if n > 0 { save() }
        return n
    }

    /// Kept for older call sites: "grant" used to mean "the child used it".
    func grant(minutes: Int, to childID: UUID, note: String = "") {
        markScreenTimeUsed(minutes: minutes, by: childID, note: note)
    }

    @discardableResult
    func undoScreenTimeGift(_ entryID: UUID) -> ScreenTime.UndoResult {
        let r = ScreenTime.undo(entryID: entryID, data: &data)
        if r == .undone { save() }
        return r
    }

    func unseenGifts(for childID: UUID) -> [LedgerEntry] { ScreenTime.unseenGifts(childID: childID, data: data) }

    func markGiftsSeen(for childID: UUID) {
        guard !unseenGifts(for: childID).isEmpty else { return }
        ScreenTime.markGiftsSeen(childID: childID, data: &data)
        save()
    }

    /// A parent pays out pocket money.
    func pay(cents: Int, to childID: UUID, note: String = "") {
        guard cents > 0 else { return }
        data.ledger.append(LedgerEntry(childID: childID, kind: .paid, cents: -cents, note: note.isEmpty ? "Paid out" : note))
        save()
    }

    func adjust(minutes: Int, cents: Int, for childID: UUID, note: String) {
        guard minutes != 0 || cents != 0 else { return }
        data.ledger.append(LedgerEntry(childID: childID, kind: .adjustment, minutes: minutes, cents: cents, note: note.isEmpty ? "Adjustment" : note))
        save()
    }

    func deleteLedgerEntry(_ id: UUID) {
        data.ledger.removeAll { $0.id == id }
        save()
    }

    // MARK: Personalised stories

    var pendingStories: [Story] { data.generatedStories.filter { $0.approved != true }.sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) } }
    var approvedStories: [Story] { data.generatedStories.filter { $0.approved == true }.sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) } }

    func addGenerated(_ story: Story) {
        data.generatedStories.append(story)
        save()
    }

    func approve(storyID: String) {
        guard let i = data.generatedStories.firstIndex(where: { $0.id == storyID }) else { return }
        data.generatedStories[i].approved = true
        save()
    }

    func deleteGenerated(storyID: String) {
        data.generatedStories.removeAll { $0.id == storyID }
        save()
    }

    // MARK: Settings

    var settings: AppSettings { data.settings }

    func update(settings: AppSettings) {
        data.settings = settings
        save()
    }
}
