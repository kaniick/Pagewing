import XCTest
@testable import PagewingCore

/// Two or more devices syncing through a fake iCloud zone: fetch, merge, upload.
private struct Device {
    var id: String
    var data: FamilyData
    var synced: [String: Data] = [:]

    mutating func act(_ change: (inout FamilyData) -> Void) {
        DeviceIdentity.current = id
        change(&data)
    }

    mutating func fetch(_ cloud: [String: Data]) {
        DeviceIdentity.current = id
        let remote = cloud.filter { synced[$0.key] != $0.value }.map { SyncItem(name: $0.key, payload: $0.value) }
        let gone = synced.keys.filter { cloud[$0] == nil }
        FamilySync.apply(remote, deletions: gone, to: &data, synced: &synced)
    }

    /// Fetch then upload, like CKSyncEngine does (a save against a stale copy is refused and merged first).
    mutating func sync(_ cloud: inout [String: Data]) {
        fetch(cloud)
        let changes = FamilySync.pending(data, synced: synced)
        let items = FamilySync.items(data)
        for name in changes.saves { cloud[name] = items[name]; synced[name] = items[name] }
        for name in changes.deletes { cloud[name] = nil; synced[name] = nil }
    }
}

final class FamilySyncTests: XCTestCase {
    private var cloud: [String: Data] = [:]

    override func setUp() {
        cloud = [:]
        DeviceIdentity.current = "test"
    }

    /// A family set up on the iPad, then a second device that joins and fetches everything.
    private func pair(_ setup: (inout FamilyData) -> Void = { _ in }) -> (Device, Device, UUID) {
        var ipad = Device(id: "ipad", data: FamilyData(children: [ChildProfile(firstName: "Thea", age: 8)]))
        ipad.act(setup)
        ipad.sync(&cloud)
        var phone = Device(id: "phone", data: FamilyData())
        phone.sync(&cloud)
        return (ipad, phone, ipad.data.children[0].id)
    }

    private func converge(_ devices: inout [Device]) {
        for _ in 0..<3 { for i in devices.indices { devices[i].sync(&cloud) } }
    }

    private func assertSame(_ a: Device, _ b: Device, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(FamilySync.items(a.data), FamilySync.items(b.data), "devices differ", file: file, line: line)
        XCTAssertTrue(FamilySync.pending(a.data, synced: a.synced).isEmpty, file: file, line: line)
        XCTAssertTrue(FamilySync.pending(b.data, synced: b.synced).isEmpty, file: file, line: line)
    }

    func testJoiningDeviceGetsTheWholeFamily() {
        let (ipad, phone, id) = pair { d in
            ScreenTime.give(minutes: 15, to: d.children[0].id, givenBy: "Dad", data: &d)
            _ = Practice.add("the", childID: d.children[0].id, data: &d)
        }
        XCTAssertEqual(phone.data.children.map(\.firstName), ["Thea"])
        XCTAssertEqual(ScreenTime.available(childID: id, data: phone.data), 15)
        XCTAssertEqual(phone.data.practice.map(\.word), ["the"])
        assertSame(ipad, phone)
    }

    func testScreenTimeGivenOnTwoDevicesAtOnceIsAddedUp() {
        var (ipad, phone, id) = pair()
        ipad.act { ScreenTime.give(minutes: 15, to: id, givenBy: "Dad", data: &$0) }
        phone.act { ScreenTime.give(minutes: 10, to: id, givenBy: "Mom", data: &$0) }
        phone.act { ScreenTime.markUsed(minutes: 5, by: id, data: &$0) }
        var all = [ipad, phone]
        converge(&all)
        XCTAssertEqual(ScreenTime.available(childID: id, data: all[0].data), 20)
        XCTAssertEqual(all[0].data.ledger.count, 3)
        assertSame(all[0], all[1])
    }

    func testSkipsAndStarsAreNeverLostOrDoubled() {
        var (ipad, phone, id) = pair { d in
            let c = d.children[0]
            for n in 0..<6 {
                d.records.append(ReadingRecord(childID: c.id, storyID: "s\(n)", storyTitle: "S", level: c.level, genre: .fiction,
                                               generated: false, date: Date(), wordsRead: 50, questionCount: 3, firstTryCorrect: 3,
                                               hearWordCount: 0, durationSeconds: 60, stars: 3, xp: 50, minutesEarned: 0, centsEarned: 0))
            }
        }
        // Both devices trade 15 stars for 3 skips while offline, then the phone uses one skip.
        XCTAssertEqual(ipad.data.children[0].rewards.skipPackStars, 15)
        ipad.act { _ = Skips.buy(childID: id, data: &$0) }
        phone.act { _ = Skips.buy(childID: id, data: &$0) }
        phone.act { d in var free = 99; _ = Skips.use(childID: id, freeUsed: &free, data: &d) }
        var all = [ipad, phone]
        converge(&all)
        let d = all[0].data
        XCTAssertEqual(d.starSpends.count, 2)
        XCTAssertEqual(d.wallet(for: id).bankedSkips, 5, "3 + 3 bought, 1 used")
        // 18 stars earned; each device spent 15 offline. Both trades stand (no skip is taken back) and the balance shows 0.
        XCTAssertEqual(Progression.stats(for: d.children[0], in: d).totalStars, 0)
        XCTAssertEqual(Progression.stats(for: d.children[0], in: d).starsSpent, 30)
        assertSame(all[0], all[1])
    }

    func testPracticeProgressFromBothDevicesIsKept() throws {
        var (ipad, phone, id) = pair { d in _ = Practice.add("the", childID: d.children[0].id, data: &d) }
        let word = try XCTUnwrap(ipad.data.practice.first?.id)
        let s1 = UUID(), s2 = UUID(), s3 = UUID()
        ipad.act { _ = Practice.success(wordID: word, session: s1, data: &$0) }
        ipad.act { _ = Practice.spelled(wordID: word, session: s1, data: &$0) }
        phone.act { _ = Practice.success(wordID: word, session: s2, data: &$0) }
        phone.act { _ = Practice.success(wordID: word, session: s3, data: &$0) }
        phone.act { _ = Practice.spelled(wordID: word, session: s2, data: &$0) }
        var all = [ipad, phone]
        converge(&all)
        let w = try XCTUnwrap(all[0].data.practice.first)
        XCTAssertEqual(Set(w.successSessions), [s1, s2, s3])
        XCTAssertEqual(Set(w.spellSessions), [s1, s2])
        XCTAssertNil(w.masteredAt)
        _ = id
        assertSame(all[0], all[1])
    }

    func testSameWordAddedOnTwoDevicesBecomesOneEntry() {
        var (ipad, phone, id) = pair()
        ipad.act { _ = Practice.add("knee", childID: id, data: &$0) }
        phone.act { _ = Practice.add("Knee", childID: id, data: &$0) }
        let s = UUID()
        phone.act { d in _ = Practice.success(wordID: d.practice[0].id, session: s, data: &d) }
        var all = [ipad, phone]
        converge(&all)
        XCTAssertEqual(all[0].data.practice.count, 1)
        XCTAssertEqual(all[0].data.practice.first?.successSessions, [s])
        assertSame(all[0], all[1])
    }

    func testMasteryAndBonusStarsSurviveAConflict() throws {
        var (ipad, phone, id) = pair { d in
            d.children[0].spellingEnabled = false
            _ = Practice.add("the", childID: d.children[0].id, data: &d)
        }
        let word = try XCTUnwrap(ipad.data.practice.first?.id)
        for _ in 0..<3 { ipad.act { _ = Practice.success(wordID: word, session: UUID(), data: &$0) } }
        XCTAssertNotNil(ipad.data.practice[0].masteredAt)
        phone.act { _ = Practice.success(wordID: word, session: UUID(), data: &$0) }
        var all = [ipad, phone]
        converge(&all)
        XCTAssertNotNil(all[1].data.practice[0].masteredAt)
        XCTAssertEqual(all[1].data.wallet(for: id).bonusStars, Practice.masteryStars)
        XCTAssertEqual(all[1].data.wallet(for: id).bonusXP, Practice.masteryXP)
        assertSame(all[0], all[1])
    }

    func testProfileEditsToDifferentFieldsBothWin() {
        var (ipad, phone, id) = pair()
        ipad.act { $0.children[0].theme = .night }
        phone.act { $0.children[0].maxSpellingBlanks = 5 }
        var all = [ipad, phone]
        converge(&all)
        let c = all[0].data.children.first { $0.id == id }
        XCTAssertEqual(c?.theme, .night)
        XCTAssertEqual(c?.maxSpellingBlanks, 5)
        assertSame(all[0], all[1])
    }

    func testLevelTakesTheHigherWhenBothChangeIt() {
        var (ipad, phone, _) = pair { $0.children[0].level = 3 }
        ipad.act { $0.children[0].level = 4 }
        phone.act { $0.children[0].level = 5 }
        var all = [ipad, phone]
        converge(&all)
        XCTAssertEqual(all[0].data.children[0].level, 5)
        assertSame(all[0], all[1])
    }

    func testAParentCanStillLowerALevel() {
        var (ipad, phone, _) = pair { $0.children[0].level = 6 }
        ipad.act { $0.children[0].level = 4 }
        var all = [ipad, phone]
        converge(&all)
        XCTAssertEqual(all[1].data.children[0].level, 4, "only one side changed it, so that change wins")
        assertSame(all[0], all[1])
    }

    func testSettingsLastWriterWinsPerField() {
        var (ipad, phone, _) = pair()
        ipad.act { $0.settings.storiesToLevelUp = 6 }
        phone.act { $0.settings.allowTapToAdvance = true }
        var all = [ipad, phone]
        converge(&all)
        XCTAssertEqual(all[0].data.settings.storiesToLevelUp, 6)
        XCTAssertTrue(all[0].data.settings.allowTapToAdvance)
        assertSame(all[0], all[1])
    }

    func testUndoAndDeleteChildReachTheOtherDevice() throws {
        var (ipad, phone, id) = pair()
        var given: LedgerEntry?
        ipad.act { given = ScreenTime.give(minutes: 30, to: id, data: &$0) }
        let gift = try XCTUnwrap(given)
        ipad.sync(&cloud)
        phone.sync(&cloud)
        XCTAssertEqual(ScreenTime.available(childID: id, data: phone.data), 30)
        ipad.act { _ = ScreenTime.undo(entryID: gift.id, data: &$0) }
        ipad.sync(&cloud)
        phone.sync(&cloud)
        XCTAssertEqual(ScreenTime.available(childID: id, data: phone.data), 0)

        phone.act { d in _ = Practice.add("cat", childID: id, data: &d) }
        phone.sync(&cloud)
        ipad.sync(&cloud)
        ipad.act { FamilySync.remove(FamilySync.name(.child, id.uuidString), from: &$0) }
        var all = [ipad, phone]
        converge(&all)
        XCTAssertTrue(all[1].data.children.isEmpty)
        XCTAssertTrue(all[1].data.practice.isEmpty)
        XCTAssertEqual(cloud.keys.filter { !$0.hasPrefix("settings_") }, [])
    }

    func testCelebrationSeenOnEitherDeviceStaysSeen() throws {
        var (ipad, phone, id) = pair { d in ScreenTime.give(minutes: 5, to: d.children[0].id, data: &d) }
        phone.act { ScreenTime.markGiftsSeen(childID: id, data: &$0) }
        ipad.act { $0.ledger[0].note = "Chores" }
        var all = [ipad, phone]
        converge(&all)
        XCTAssertTrue(ScreenTime.unseenGifts(childID: id, data: all[0].data).isEmpty)
        assertSame(all[0], all[1])
    }

    func testFourDevicesConverge() {
        var (ipad, phone, id) = pair()
        var momPad = Device(id: "mom-ipad", data: FamilyData())
        var momPhone = Device(id: "mom-phone", data: FamilyData())
        momPad.sync(&cloud)
        momPhone.sync(&cloud)
        ipad.act { ScreenTime.give(minutes: 10, to: id, data: &$0) }
        phone.act { ScreenTime.give(minutes: 10, to: id, data: &$0) }
        momPad.act { ScreenTime.give(minutes: 10, to: id, data: &$0) }
        momPhone.act { ScreenTime.give(minutes: 10, to: id, data: &$0) }
        momPhone.act { $0.children.append(ChildProfile(firstName: "Luca", age: 5)) }
        var all = [ipad, phone, momPad, momPhone]
        converge(&all)
        for d in all {
            XCTAssertEqual(ScreenTime.available(childID: id, data: d.data), 40)
            XCTAssertEqual(Set(d.data.children.map(\.firstName)), ["Thea", "Luca"])
        }
        assertSame(all[0], all[3])
    }

    func testNothingToUploadAfterSync() {
        var (ipad, phone, _) = pair()
        XCTAssertTrue(FamilySync.pending(ipad.data, synced: ipad.synced).isEmpty)
        XCTAssertTrue(FamilySync.pending(phone.data, synced: phone.synced).isEmpty)
        ipad.act { $0.children[0].age = 9 }
        XCTAssertEqual(FamilySync.pending(ipad.data, synced: ipad.synced).saves, [FamilySync.name(.child, ipad.data.children[0].id.uuidString)])
        phone.sync(&cloud)
    }

    func testUploadsProfilesFirst() {
        var d = FamilyData(children: [ChildProfile(firstName: "Thea", age: 8)])
        ScreenTime.give(minutes: 5, to: d.children[0].id, data: &d)
        let saves = FamilySync.pending(d, synced: [:]).saves
        XCTAssertEqual(saves.first.flatMap(FamilySync.kind(of:)), .child)
        XCTAssertEqual(saves.last.flatMap(FamilySync.kind(of:)), .settings)
    }

    // MARK: Joining with data already on the device

    func testAdoptMergesSameNameChildWithoutDuplicates() {
        DeviceIdentity.current = "ipad"
        var family = FamilyData(children: [ChildProfile(firstName: "Thea", age: 8, level: 3)])
        let theaFamily = family.children[0].id
        ScreenTime.give(minutes: 15, to: theaFamily, data: &family)
        var w = family.wallet(for: theaFamily); w.bankedSkips = 2; family.setWallet(w)
        _ = Practice.add("the", childID: theaFamily, data: &family)

        DeviceIdentity.current = "mom-ipad"
        var mine = FamilyData(children: [ChildProfile(firstName: " thea ", age: 8, level: 5), ChildProfile(firstName: "Luca", age: 5)])
        let theaMine = mine.children[0].id
        ScreenTime.give(minutes: 10, to: theaMine, data: &mine)
        var w2 = mine.wallet(for: theaMine); w2.bankedSkips = 3; mine.setWallet(w2)
        _ = Practice.add("The", childID: theaMine, data: &mine)
        _ = Practice.add("knee", childID: theaMine, data: &mine)

        let merged = FamilySync.adopt(mine, into: family)
        XCTAssertEqual(merged.children.map(\.firstName), ["Thea", "Luca"])
        XCTAssertEqual(merged.children[0].id, theaFamily)
        XCTAssertEqual(merged.children[0].level, 5)
        XCTAssertEqual(ScreenTime.available(childID: theaFamily, data: merged), 25)
        XCTAssertEqual(merged.wallet(for: theaFamily).bankedSkips, 5)
        XCTAssertEqual(Set(merged.practice.filter { $0.childID == theaFamily }.map(\.word)), ["the", "knee"])
        XCTAssertFalse(merged.ledger.contains { $0.childID == theaMine })
    }

    func testAdoptTwiceAddsNothing() {
        let family = FamilyData(children: [ChildProfile(firstName: "Thea", age: 8)])
        var mine = FamilyData(children: [ChildProfile(firstName: "Thea", age: 8)])
        ScreenTime.give(minutes: 10, to: mine.children[0].id, data: &mine)
        let once = FamilySync.adopt(mine, into: family)
        let twice = FamilySync.adopt(once, into: once)
        XCTAssertEqual(FamilySync.items(once), FamilySync.items(twice))
    }

    // MARK: Wallet counters

    func testOldWalletFilesKeepTheirTotals() throws {
        DeviceIdentity.current = "dev1"
        let id = UUID()
        let json = Data(#"{"childID":"\#(id.uuidString)","bankedSkips":4,"bonusStars":2,"bonusXP":30}"#.utf8)
        var w = try JSONDecoder().decode(SkipWallet.self, from: json)
        XCTAssertEqual(w.bankedSkips, 4)
        XCTAssertEqual(w.bonusStars, 2)
        XCTAssertEqual(w.bonusXP, 30)
        w.bankedSkips -= 1
        XCTAssertEqual(w.bankedSkips, 3)
        let again = try JSONDecoder().decode(SkipWallet.self, from: JSONEncoder().encode(w))
        XCTAssertEqual(again, w)
    }

    func testWalletMergeIsIdempotentAndOrderFree() {
        DeviceIdentity.current = "a"
        var a = SkipWallet(childID: UUID(), bankedSkips: 3)
        var b = a
        DeviceIdentity.current = "b"
        b.bankedSkips -= 1
        b.bonusStars += 1
        DeviceIdentity.current = "a"
        a.bankedSkips += 3
        XCTAssertEqual(a.merged(with: b).bankedSkips, 5)
        XCTAssertEqual(a.merged(with: b), b.merged(with: a))
        XCTAssertEqual(a.merged(with: b).merged(with: b), a.merged(with: b))
        XCTAssertEqual(a.merged(with: b).bonusStars, 1)
    }

    func testRecordNames() {
        XCTAssertEqual(FamilySync.kind(of: "practice_ABC"), .practice)
        XCTAssertEqual(FamilySync.id(of: "trophy_X_first-story"), "X_first-story")
        XCTAssertNil(FamilySync.kind(of: "nonsense"))
    }
}
