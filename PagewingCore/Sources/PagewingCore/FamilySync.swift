import Foundation
import Synchronization

/// Names this device in per-device counters (see WalletCounter). The app sets it at launch to a
/// random id kept on the device; tests set their own.
public enum DeviceIdentity {
    private static let storage = Mutex<String>("local")

    public static var current: String {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }
}

/// The kinds of things a family syncs. Each child, story read, ledger line, star trade, wallet,
/// practice word, trophy and the family settings is its own small record, so two devices
/// changing different things never collide.
public enum SyncKind: String, Codable, Sendable, CaseIterable {
    case child, record, ledger, story, spend, wallet, practice, trophy, settings

    /// Upload order: profiles first so a device that is part-way through a fetch already knows the children.
    var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

/// One record as stored in iCloud: its name and its JSON body.
public struct SyncItem: Sendable, Hashable {
    public var name: String
    public var payload: Data

    public init(name: String, payload: Data) {
        self.name = name
        self.payload = payload
    }

    public var kind: SyncKind? { FamilySync.kind(of: name) }
}

/// Pure merge and diff logic for family sync. The CloudKit plumbing lives in the app; this part
/// decides what to upload and how to combine changes, and it never loses stars, minutes or progress:
///
/// - Things that only ever get added (stories read, ledger lines, star trades, trophies) are unions
///   of entries with unique ids, never totals.
/// - Wallet counters are per-device grow-only counters (WalletCounter), merged by taking the max per device.
/// - Practice words merge their say and spell sessions; mastery keeps the earliest date.
/// - Profiles, settings and stories merge field by field against the last synced copy, so two
///   people changing different fields both win; when both change the same field the later write wins,
///   except a reader's level, which takes the higher.
public enum FamilySync {
    /// The CloudKit zone that holds one family, in the creating parent's private database.
    public static let zoneName = "PagewingFamily"
    /// The one CloudKit record type. Its "payload" field is encrypted.
    public static let recordType = "PWItem"
    static let settingsID = "family"

    // MARK: Names

    public static func name(_ kind: SyncKind, _ id: String) -> String { kind.rawValue + "_" + id }

    public static func kind(of name: String) -> SyncKind? {
        guard let i = name.firstIndex(of: "_") else { return nil }
        return SyncKind(rawValue: String(name[..<i]))
    }

    static func id(of name: String) -> String {
        guard let i = name.firstIndex(of: "_") else { return name }
        return String(name[name.index(after: i)...])
    }

    // MARK: Encoding

    static func encode<T: Encodable>(_ value: T) -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return (try? e.encode(value)) ?? Data()
    }

    static func decode<T: Decodable>(_ type: T.Type, _ data: Data) -> T? {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try? d.decode(type, from: data)
    }

    /// Every record the family data makes, by name.
    public static func items(_ data: FamilyData) -> [String: Data] {
        var out: [String: Data] = [:]
        func put<T: Encodable>(_ k: SyncKind, _ id: String, _ v: T) { out[name(k, id)] = encode(v) }
        for c in data.children { put(.child, c.id.uuidString, c) }
        for r in data.records { put(.record, r.id.uuidString, r) }
        for e in data.ledger { put(.ledger, e.id.uuidString, e) }
        for s in data.generatedStories { put(.story, s.id, s) }
        for s in data.starSpends { put(.spend, s.id.uuidString, s) }
        for w in data.wallets { put(.wallet, w.childID.uuidString, w) }
        for p in data.practice { put(.practice, p.id.uuidString, p) }
        for t in data.trophyUnlocks { put(.trophy, t.childID.uuidString + "_" + t.trophyID, t) }
        put(.settings, settingsID, data.settings)
        return out
    }

    /// What this device still has to send: records new or changed since iCloud last had them, and
    /// records iCloud has that were deleted here.
    public struct Changes: Sendable, Equatable {
        public var saves: [String]
        public var deletes: [String]
        public var isEmpty: Bool { saves.isEmpty && deletes.isEmpty }
    }

    /// synced: per record name, the body iCloud last had (as this app version encodes it).
    public static func pending(_ data: FamilyData, synced: [String: Data]) -> Changes {
        let local = items(data)
        let saves = local.filter { synced[$0.key] != $0.value }.map(\.key).sorted(by: uploadOrder)
        let deletes = synced.keys.filter { local[$0] == nil }.sorted()
        return Changes(saves: saves, deletes: deletes)
    }

    static func uploadOrder(_ a: String, _ b: String) -> Bool {
        let ka = kind(of: a)?.order ?? 99, kb = kind(of: b)?.order ?? 99
        return ka != kb ? ka < kb : a < b
    }

    /// The body as this app version writes it, so harmless encoding differences never look like changes.
    public static func normalized(_ name: String, _ payload: Data) -> Data {
        guard let kind = kind(of: name) else { return payload }
        switch kind {
        case .child: return decode(ChildProfile.self, payload).map(encode) ?? payload
        case .record: return decode(ReadingRecord.self, payload).map(encode) ?? payload
        case .ledger: return decode(LedgerEntry.self, payload).map(encode) ?? payload
        case .story: return decode(Story.self, payload).map(encode) ?? payload
        case .spend: return decode(StarSpend.self, payload).map(encode) ?? payload
        case .wallet: return decode(SkipWallet.self, payload).map(encode) ?? payload
        case .practice: return decode(PracticeWord.self, payload).map(encode) ?? payload
        case .trophy: return decode(TrophyUnlock.self, payload).map(encode) ?? payload
        case .settings: return decode(AppSettings.self, payload).map(encode) ?? payload
        }
    }

    // MARK: Applying fetched changes

    /// Applies records fetched from iCloud (or returned by a failed save as the server's copy).
    /// A record changed only in iCloud is taken as it is; one changed here too is merged, and the
    /// merged copy is then pending upload. A record deleted here and not yet uploaded stays deleted.
    public static func apply(_ remote: [SyncItem], deletions: [String] = [], to data: inout FamilyData,
                             synced: inout [String: Data]) {
        var local = items(data)
        for item in remote {
            guard let kind = kind(of: item.name) else { continue }
            let theirs = normalized(item.name, item.payload)
            let base = synced[item.name]
            synced[item.name] = theirs
            let result: Data
            if let mine = local[item.name] {
                if mine == theirs { continue }
                if mine == base {
                    result = theirs
                } else {
                    result = resolve(kind, base: base, local: mine, remote: theirs) ?? theirs
                }
            } else if base != nil {
                continue
            } else {
                result = theirs
            }
            if install(item.name, result, into: &data) { local[item.name] = result }
        }
        for name in deletions {
            synced[name] = nil
            remove(name, from: &data)
        }
        normalize(&data)
    }

    /// Puts one record into the family data, replacing the copy with the same id.
    @discardableResult
    static func install(_ name: String, _ payload: Data, into data: inout FamilyData) -> Bool {
        guard let kind = kind(of: name) else { return false }
        func upsert<T>(_ value: T?, _ array: inout [T], _ same: (T, T) -> Bool) -> Bool {
            guard let value else { return false }
            if let i = array.firstIndex(where: { same($0, value) }) { array[i] = value } else { array.append(value) }
            return true
        }
        switch kind {
        case .child: return upsert(decode(ChildProfile.self, payload), &data.children) { $0.id == $1.id }
        case .record: return upsert(decode(ReadingRecord.self, payload), &data.records) { $0.id == $1.id }
        case .ledger: return upsert(decode(LedgerEntry.self, payload), &data.ledger) { $0.id == $1.id }
        case .story: return upsert(decode(Story.self, payload), &data.generatedStories) { $0.id == $1.id }
        case .spend: return upsert(decode(StarSpend.self, payload), &data.starSpends) { $0.id == $1.id }
        case .wallet: return upsert(decode(SkipWallet.self, payload), &data.wallets) { $0.childID == $1.childID }
        case .practice: return upsert(decode(PracticeWord.self, payload), &data.practice) { $0.id == $1.id }
        case .trophy:
            return upsert(decode(TrophyUnlock.self, payload), &data.trophyUnlocks) { $0.childID == $1.childID && $0.trophyID == $1.trophyID }
        case .settings:
            guard let s = decode(AppSettings.self, payload) else { return false }
            data.settings = s
            return true
        }
    }

    /// Removes one record. Removing a child removes everything that belongs to them.
    static func remove(_ name: String, from data: inout FamilyData) {
        guard let kind = kind(of: name) else { return }
        let id = id(of: name)
        let uuid = UUID(uuidString: id)
        switch kind {
        case .child:
            guard let uuid else { return }
            data.children.removeAll { $0.id == uuid }
            data.records.removeAll { $0.childID == uuid }
            data.ledger.removeAll { $0.childID == uuid }
            data.generatedStories.removeAll { $0.childID == uuid }
            data.starSpends.removeAll { $0.childID == uuid }
            data.wallets.removeAll { $0.childID == uuid }
            data.practice.removeAll { $0.childID == uuid }
            data.trophyUnlocks.removeAll { $0.childID == uuid }
        case .record: data.records.removeAll { $0.id == uuid }
        case .ledger: data.ledger.removeAll { $0.id == uuid }
        case .story: data.generatedStories.removeAll { $0.id == id }
        case .spend: data.starSpends.removeAll { $0.id == uuid }
        case .wallet: data.wallets.removeAll { $0.childID == uuid }
        case .practice: data.practice.removeAll { $0.id == uuid }
        case .trophy: data.trophyUnlocks.removeAll { $0.childID.uuidString + "_" + $0.trophyID == id }
        case .settings: break
        }
    }

    /// Two devices can add the same practice word for a child at the same time; they become one entry
    /// (the lower id, the same choice on every device) with both entries' progress.
    public static func normalize(_ data: inout FamilyData) {
        var seen: [String: Int] = [:]
        var drop = IndexSet()
        let order = data.practice.indices.sorted { data.practice[$0].id.uuidString < data.practice[$1].id.uuidString }
        for i in order {
            let key = data.practice[i].childID.uuidString + "|" + data.practice[i].word
            if let keep = seen[key] {
                var merged = mergePractice(data.practice[keep], data.practice[i])
                merged.id = data.practice[keep].id
                data.practice[keep] = merged
                drop.insert(i)
            } else {
                seen[key] = i
            }
        }
        for i in drop.reversed() { data.practice.remove(at: i) }
    }

    // MARK: Merging one record changed on both sides

    /// The merged body for a record changed both here and in iCloud since the last sync.
    public static func resolve(_ kind: SyncKind, base: Data?, local: Data, remote: Data) -> Data? {
        switch kind {
        case .child:
            return threeWay(base, local, remote) { key, l, r in
                if key == "level", let li = l as? Int, let ri = r as? Int { return max(li, ri) }
                return l
            }
        case .settings:
            return threeWay(base, local, remote) { _, l, _ in l }
        case .story:
            return threeWay(base, local, remote) { key, l, r in
                if key == "approved" { return (l as? Bool == true) || (r as? Bool == true) }
                return l
            }
        case .ledger:
            guard let l = decode(LedgerEntry.self, local), var m = decode(LedgerEntry.self, remote) else { return nil }
            if l.seenByChild == true { m.seenByChild = true }
            return encode(m)
        case .record, .spend:
            return remote
        case .wallet:
            guard let l = decode(SkipWallet.self, local), let r = decode(SkipWallet.self, remote) else { return nil }
            return encode(l.merged(with: r))
        case .practice:
            guard let l = decode(PracticeWord.self, local), let r = decode(PracticeWord.self, remote) else { return nil }
            return encode(mergePractice(l, r))
        case .trophy:
            guard let l = decode(TrophyUnlock.self, local), let r = decode(TrophyUnlock.self, remote) else { return nil }
            return encode(l.date <= r.date ? l : r)
        }
    }

    /// Practice progress from both copies: every session counted once, the most skips, the earliest mastery.
    public static func mergePractice(_ a: PracticeWord, _ b: PracticeWord) -> PracticeWord {
        var m = b.lastSkipped >= a.lastSkipped ? b : a
        m.id = a.id
        m.skipCount = max(a.skipCount, b.skipCount)
        m.firstSkipped = min(a.firstSkipped, b.firstSkipped)
        m.lastSkipped = max(a.lastSkipped, b.lastSkipped)
        (m.successSessions, m.successDates) = union(a.successSessions, a.successDates, b.successSessions, b.successDates)
        (m.spellSessions, m.spellDates) = union(a.spellSessions, a.spellDates, b.spellSessions, b.spellDates)
        m.masteredAt = [a.masteredAt, b.masteredAt].compactMap { $0 }.min()
        m.addedByParent = a.addedByParent || b.addedByParent
        return m
    }

    static func union(_ s1: [UUID], _ d1: [Date], _ s2: [UUID], _ d2: [Date]) -> ([UUID], [Date]) {
        var pairs: [(UUID, Date)] = []
        var seen = Set<UUID>()
        for (sessions, dates) in [(s1, d1), (s2, d2)] {
            for (i, s) in sessions.enumerated() where !seen.contains(s) {
                seen.insert(s)
                pairs.append((s, dates.indices.contains(i) ? dates[i] : (dates.last ?? Date(timeIntervalSince1970: 0))))
            }
        }
        pairs.sort { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0.uuidString < $1.0.uuidString }
        return (pairs.map(\.0), pairs.map(\.1))
    }

    /// Field-by-field merge of two JSON objects against their common base. A field changed on one side
    /// only takes that side; a field changed on both sides goes to conflict(key, local, remote).
    static func threeWay(_ base: Data?, _ local: Data, _ remote: Data, conflict: (String, Any, Any) -> Any) -> Data? {
        guard let l = object(local), let r = object(remote) else { return nil }
        let b = base.flatMap(object) ?? [:]
        var out = r
        for key in Set(l.keys).union(r.keys) {
            let lv = l[key], rv = r[key], bv = b[key]
            if same(lv, rv) || same(lv, bv) { continue }
            if same(rv, bv) { out[key] = lv; continue }
            if let lv, let rv { out[key] = conflict(key, lv, rv) } else { out[key] = lv ?? rv }
        }
        return try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])
    }

    static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func same(_ a: Any?, _ b: Any?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (a?, b?):
            let ca = try? JSONSerialization.data(withJSONObject: [a], options: [.sortedKeys])
            let cb = try? JSONSerialization.data(withJSONObject: [b], options: [.sortedKeys])
            return ca != nil && ca == cb
        default: return false
        }
    }

    // MARK: Joining a family with data already on this device

    /// Folds a device's own data into the family it is joining. Children with the same first name
    /// (ignoring case and accents) become one child: their stories, ledger, stars, skips, practice
    /// words and trophies all move over, nothing is counted twice, and the higher level is kept.
    /// The family's settings and profiles otherwise stay as they are.
    public static func adopt(_ incoming: FamilyData, into family: FamilyData) -> FamilyData {
        var out = family
        var map: [UUID: UUID] = [:]
        var matched = Set<UUID>()
        for c in incoming.children {
            if out.children.contains(where: { $0.id == c.id }) {
                map[c.id] = c.id
                matched.insert(c.id)
            } else if let i = out.children.firstIndex(where: { !matched.contains($0.id) && nameKey($0.firstName) == nameKey(c.firstName) }) {
                map[c.id] = out.children[i].id
                matched.insert(out.children[i].id)
                if !out.children[i].levelLocked { out.children[i].level = max(out.children[i].level, c.level) }
            } else {
                out.children.append(c)
                map[c.id] = c.id
                matched.insert(c.id)
            }
        }
        func m(_ id: UUID) -> UUID { map[id] ?? id }

        let records = Set(out.records.map(\.id))
        for var r in incoming.records where !records.contains(r.id) { r.childID = m(r.childID); out.records.append(r) }
        let ledger = Set(out.ledger.map(\.id))
        for var e in incoming.ledger where !ledger.contains(e.id) { e.childID = m(e.childID); out.ledger.append(e) }
        let spends = Set(out.starSpends.map(\.id))
        for var s in incoming.starSpends where !spends.contains(s.id) { s.childID = m(s.childID); out.starSpends.append(s) }
        let stories = Set(out.generatedStories.map(\.id))
        for var s in incoming.generatedStories where !stories.contains(s.id) {
            s.childID = s.childID.map(m)
            out.generatedStories.append(s)
        }
        for var w in incoming.wallets {
            w.childID = m(w.childID)
            if let i = out.wallets.firstIndex(where: { $0.childID == w.childID }) {
                out.wallets[i] = out.wallets[i].merged(with: w)
            } else {
                out.wallets.append(w)
            }
        }
        for var p in incoming.practice {
            p.childID = m(p.childID)
            if let i = out.practice.firstIndex(where: { $0.id == p.id }) {
                out.practice[i] = mergePractice(out.practice[i], p)
            } else {
                out.practice.append(p)
            }
        }
        for var t in incoming.trophyUnlocks {
            t.childID = m(t.childID)
            if let i = out.trophyUnlocks.firstIndex(where: { $0.childID == t.childID && $0.trophyID == t.trophyID }) {
                if t.date < out.trophyUnlocks[i].date { out.trophyUnlocks[i].date = t.date }
            } else {
                out.trophyUnlocks.append(t)
            }
        }
        normalize(&out)
        return out
    }

    static func nameKey(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}
