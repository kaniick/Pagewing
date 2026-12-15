import CloudKit
import Foundation
import Observation
import PagewingCore
import UIKit

/// Family sync through the family's own iCloud (CloudKit), with no Pagewing server.
///
/// - The parent who sets up the family owns a "PagewingFamily" zone in their private iCloud database.
///   Their other devices (same Apple ID) find it and sync automatically.
/// - The other parent joins with their own Apple ID through a CKShare invite link; their devices read
///   and write the same zone through the shared database.
/// - The family file on the device stays the source of truth for the screens. CKSyncEngine sends
///   local changes and fetches remote ones (with push, so they arrive within seconds); merges come
///   from FamilySync in PagewingCore, which never loses stars, minutes or progress.
/// - Each record's body is in an encrypted field, so kids' names and progress are end-to-end
///   encrypted where the account supports it. Voice audio is never stored, so never synced.
@MainActor
@Observable
final class FamilySyncController {
    static let containerID = "iCloud.com.innovativeholdings.pagewing"
    nonisolated static let payloadKey = "payload"
    /// The controller for share links the system hands to the scene delegate.
    static weak var shared: FamilySyncController?
    /// A share link opened before the controller existed (cold launch).
    static var pendingMetadata: CKShare.Metadata?

    enum Role: String, Codable { case owner, participant }

    struct Membership: Codable, Equatable {
        var role: Role
        var zoneName: String
        var ownerName: String
        var zoneID: CKRecordZone.ID { CKRecordZone.ID(zoneName: zoneName, ownerName: ownerName) }
    }

    enum Status: Equatable {
        case off
        case unavailable(String)
        case idle
        case syncing
        case problem(String)
    }

    /// What to do with this device's own readers when it joins a family.
    struct JoinChoice: Identifiable {
        let id = UUID()
        let childNames: [String]
        let familyName: String
    }

    private(set) var membership: Membership?
    private(set) var status: Status = .off
    private(set) var lastSync: Date?
    private(set) var account: CKAccountStatus?
    private(set) var participants: [CKShare.Participant] = []
    private(set) var share: CKShare?
    var joinChoice: JoinChoice?
    var notice: String?
    /// Screenshot mode only.
    var demo = false
    var demoRows: [ParticipantRow]?

    /// False in builds signed without the iCloud container (see docs/family-sync.md), on the simulator,
    /// in tests and in screenshot mode.
    let isAvailable: Bool

    @ObservationIgnored private unowned let model: AppModel
    @ObservationIgnored private var engine: CKSyncEngine?
    @ObservationIgnored private var engineDelegate: EngineDelegate?
    @ObservationIgnored private var store: SyncStateStore
    @ObservationIgnored private var container: CKContainer?
    @ObservationIgnored private var pendingAdopt: FamilyData?
    @ObservationIgnored private var queuedMetadata: CKShare.Metadata?

    init(model: AppModel, enabled: Bool) {
        self.model = model
        let flag = (Bundle.main.object(forInfoDictionaryKey: "PWCloudSync") as? String)?.uppercased() == "YES"
        #if targetEnvironment(simulator)
        let simulator = true
        #else
        let simulator = false
        #endif
        isAvailable = enabled && flag && !simulator
        store = SyncStateStore(directory: SyncStateStore.defaultDirectory())
        membership = store.membership
        lastSync = store.lastSync
        pendingAdopt = store.loadAdopt()
        status = isAvailable ? (membership == nil ? .off : .idle) : .unavailable(Self.notInThisBuild)
        DeviceIdentity.current = Self.deviceID()
        if isAvailable { Self.shared = self }
    }

    static let notInThisBuild = "Family sync isn't switched on in this build yet."

    /// A random id for this device, used for per-device counters. Kept in the app's preferences.
    static func deviceID() -> String {
        let key = "PWDeviceID"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }

    // MARK: Start

    func start() {
        guard isAvailable else { return }
        container = CKContainer(identifier: Self.containerID)
        Task {
            await refreshAccount()
            if let membership {
                startEngine(for: membership)
            } else if let meta = Self.pendingMetadata ?? queuedMetadata {
                Self.pendingMetadata = nil
                accept(meta)
            } else {
                await findExistingFamily()
            }
        }
    }

    func refreshAccount() async {
        guard let container else { return }
        do {
            account = try await container.accountStatus()
        } catch {
            account = .couldNotDetermine
        }
        if account != .available, membership != nil { status = .problem(accountHelp ?? "iCloud isn't available.") }
    }

    /// Fix-it text for the iCloud account, or nil when it's fine.
    var accountHelp: String? {
        switch account {
        case .available?, nil: return nil
        case .noAccount?: return "Sign in to iCloud: open Settings, tap Sign in at the top, and use your Apple Account. Then check that iCloud Drive is on and Pagewing is allowed under Settings > [your name] > iCloud > Apps Using iCloud."
        case .restricted?: return "iCloud is restricted on this device (Screen Time or device management). Allow iCloud for this device in Settings > Screen Time > Content & Privacy Restrictions."
        case .temporarilyUnavailable?: return "iCloud needs attention: open Settings > [your name] and follow the prompt (often re-entering your Apple Account password)."
        case .couldNotDetermine?: return "Couldn't check iCloud. Check the internet connection and try again."
        @unknown default: return "Couldn't check iCloud."
        }
    }

    /// A device signed in to an Apple ID that already has a family (own zone, or one shared with it) joins it.
    func findExistingFamily() async {
        guard let container, account == .available, membership == nil else { return }
        do {
            let own = try await container.privateCloudDatabase.allRecordZones()
            if let zone = own.first(where: { $0.zoneID.zoneName == FamilySync.zoneName }) {
                begin(Membership(role: .owner, zoneName: zone.zoneID.zoneName, ownerName: CKCurrentUserDefaultName), familyName: "your family")
                return
            }
            let shared = try await container.sharedCloudDatabase.allRecordZones()
            if let zone = shared.first(where: { $0.zoneID.zoneName == FamilySync.zoneName }) {
                begin(Membership(role: .participant, zoneName: zone.zoneID.zoneName, ownerName: zone.zoneID.ownerName), familyName: "the family shared with you")
            }
        } catch {
            // No network or iCloud yet; the Family & sync screen can try again.
        }
    }

    /// Starts syncing with a family found or joined. A device that already has readers asks first.
    private func begin(_ m: Membership, familyName: String) {
        if model.data.children.isEmpty {
            join(m, mergeLocal: false)
        } else {
            pendingMembership = m
            joinChoice = JoinChoice(childNames: model.data.children.map(\.firstName), familyName: familyName)
        }
    }

    @ObservationIgnored private var pendingMembership: Membership?

    /// The parent's answer to the join question: merge this device's readers in, or leave them out.
    func resolveJoin(merge: Bool) {
        joinChoice = nil
        guard let m = pendingMembership else { return }
        pendingMembership = nil
        join(m, mergeLocal: merge)
    }

    func cancelJoin() {
        joinChoice = nil
        pendingMembership = nil
    }

    private func join(_ m: Membership, mergeLocal: Bool) {
        // This device's data waits until the family's has arrived, then folds in without duplicates.
        if mergeLocal, !model.data.children.isEmpty {
            pendingAdopt = model.data
            store.saveAdopt(model.data)
        } else if !model.data.children.isEmpty {
            store.saveBackup(model.data)
        }
        model.replaceAll(with: FamilyData(), fromSync: true)
        store.reset()
        membership = m
        store.membership = m
        startEngine(for: m)
    }

    // MARK: Owner: set up a new family

    /// Makes this device's data the family's, in a zone in this parent's iCloud.
    func setUpFamily() async {
        guard isAvailable, let container else { return }
        await refreshAccount()
        guard account == .available else {
            status = .problem(accountHelp ?? "iCloud isn't available.")
            return
        }
        // Another device of this Apple ID may already have made one.
        if let zones = try? await container.privateCloudDatabase.allRecordZones(),
           zones.contains(where: { $0.zoneID.zoneName == FamilySync.zoneName }) {
            begin(Membership(role: .owner, zoneName: FamilySync.zoneName, ownerName: CKCurrentUserDefaultName), familyName: "your family")
            return
        }
        let m = Membership(role: .owner, zoneName: FamilySync.zoneName, ownerName: CKCurrentUserDefaultName)
        store.reset()
        membership = m
        store.membership = m
        startEngine(for: m)
        engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: m.zoneID))])
        queueLocalChanges()
    }

    // MARK: Engine

    private func startEngine(for m: Membership) {
        guard let container else { return }
        let db = m.role == .owner ? container.privateCloudDatabase : container.sharedCloudDatabase
        let delegate = EngineDelegate(controller: self)
        var config = CKSyncEngine.Configuration(database: db, stateSerialization: store.engineState, delegate: delegate)
        config.automaticallySync = true
        engineDelegate = delegate
        engine = CKSyncEngine(config)
        status = .idle
        queueLocalChanges()
        Task { await syncNow() }
        if m.role == .owner { Task { await loadShare() } }
    }

    private func stopEngine() {
        engine = nil
        engineDelegate = nil
    }

    /// Called after every local save: queue what changed for upload.
    func localDataChanged() {
        guard engine != nil else { return }
        queueLocalChanges()
    }

    private func queueLocalChanges() {
        guard let engine, let m = membership else { return }
        let changes = FamilySync.pending(model.data, synced: store.synced)
        guard !changes.isEmpty else { return }
        let existing = Set(engine.state.pendingRecordZoneChanges)
        var add: [CKSyncEngine.PendingRecordZoneChange] = []
        for name in changes.saves {
            let c = CKSyncEngine.PendingRecordZoneChange.saveRecord(CKRecord.ID(recordName: name, zoneID: m.zoneID))
            if !existing.contains(c) { add.append(c) }
        }
        for name in changes.deletes {
            let c = CKSyncEngine.PendingRecordZoneChange.deleteRecord(CKRecord.ID(recordName: name, zoneID: m.zoneID))
            if !existing.contains(c) { add.append(c) }
        }
        if !add.isEmpty { engine.state.add(pendingRecordZoneChanges: add) }
    }

    func syncNow() async {
        guard let engine else { return }
        status = .syncing
        do {
            try await engine.fetchChanges()
            try await engine.sendChanges()
            lastSync = Date()
            store.lastSync = lastSync
            if case .syncing = status { status = .idle }
        } catch {
            status = .problem(Self.describe(error))
        }
    }

    /// Called when the app comes to the foreground.
    func appBecameActive() {
        guard engine != nil else { return }
        Task { await syncNow() }
        if membership?.role == .owner { Task { await loadShare() } }
    }

    // MARK: Engine events (on the main actor)

    fileprivate func handle(_ event: CKSyncEngine.Event) {
        switch event {
        case .stateUpdate(let e):
            store.engineState = e.stateSerialization
        case .accountChange(let e):
            switch e.changeType {
            case .signIn:
                Task { await refreshAccount() }
            case .signOut, .switchAccounts:
                // The family's data stays on this device; sync stops until the parent sets it up again.
                stopEngine()
                membership = nil
                store.membership = nil
                store.reset()
                status = .problem("This device signed out of iCloud, so family sync stopped. Your readers are still here.")
            @unknown default:
                break
            }
        case .fetchedDatabaseChanges(let e):
            for d in e.deletions where d.zoneID == membership?.zoneID {
                zoneGone(reason: d.reason)
            }
        case .fetchedRecordZoneChanges(let e):
            var items: [SyncItem] = []
            for mod in e.modifications {
                let record = mod.record
                guard record.recordType == FamilySync.recordType else { continue }
                store.setSystemFields(record)
                if let payload = record.encryptedValues[Self.payloadKey] as? Data {
                    items.append(SyncItem(name: record.recordID.recordName, payload: payload))
                }
            }
            let deletions = e.deletions.filter { $0.recordType == FamilySync.recordType }.map(\.recordID.recordName)
            for name in deletions { store.removeSystemFields(name) }
            applyRemote(items, deletions: deletions)
        case .sentRecordZoneChanges(let e):
            for record in e.savedRecords {
                store.setSystemFields(record)
                if let payload = record.encryptedValues[Self.payloadKey] as? Data {
                    store.synced[record.recordID.recordName] = FamilySync.normalized(record.recordID.recordName, payload)
                }
            }
            for id in e.deletedRecordIDs {
                store.synced[id.recordName] = nil
                store.removeSystemFields(id.recordName)
            }
            var retry: [CKSyncEngine.PendingRecordZoneChange] = []
            var conflicts: [SyncItem] = []
            for failure in e.failedRecordSaves {
                let id = failure.record.recordID
                switch failure.error.code {
                case .serverRecordChanged:
                    if let server = failure.error.serverRecord {
                        store.setSystemFields(server)
                        if let payload = server.encryptedValues[Self.payloadKey] as? Data {
                            conflicts.append(SyncItem(name: id.recordName, payload: payload))
                        }
                    }
                    retry.append(.saveRecord(id))
                case .zoneNotFound:
                    if membership?.role == .owner {
                        engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: id.zoneID))])
                        retry.append(.saveRecord(id))
                    } else {
                        zoneGone(reason: .deleted)
                    }
                case .unknownItem:
                    store.removeSystemFields(id.recordName)
                    retry.append(.saveRecord(id))
                case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .notAuthenticated,
                     .operationCancelled, .requestRateLimited:
                    break // CKSyncEngine keeps these and tries again.
                case .quotaExceeded:
                    status = .problem("The iCloud storage of the parent who set up the family is full, so changes can't be saved there yet.")
                default:
                    status = .problem(Self.describe(failure.error))
                }
            }
            for failure in e.failedRecordDeletes where failure.value.code == .unknownItem {
                store.synced[failure.key.recordName] = nil
                engine?.state.remove(pendingRecordZoneChanges: [.deleteRecord(failure.key)])
            }
            if !conflicts.isEmpty { applyRemote(conflicts, deletions: []) }
            if !retry.isEmpty { engine?.state.add(pendingRecordZoneChanges: retry) }
            store.save()
        case .sentDatabaseChanges(let e):
            for failure in e.failedZoneSaves {
                status = .problem(Self.describe(failure.error))
            }
        case .willFetchChanges, .willSendChanges:
            status = .syncing
        case .didFetchChanges:
            if let incoming = pendingAdopt {
                pendingAdopt = nil
                store.clearAdopt()
                model.replaceAll(with: FamilySync.adopt(incoming, into: model.data), fromSync: true)
                queueLocalChanges()
            }
            lastSync = Date()
            store.lastSync = lastSync
            status = .idle
        case .didSendChanges:
            lastSync = Date()
            store.lastSync = lastSync
            status = .idle
        case .willFetchRecordZoneChanges, .didFetchRecordZoneChanges:
            break
        @unknown default:
            break
        }
    }

    private func applyRemote(_ items: [SyncItem], deletions: [String]) {
        guard !items.isEmpty || !deletions.isEmpty else { return }
        var data = model.data
        var synced = store.synced
        FamilySync.apply(items, deletions: deletions, to: &data, synced: &synced)
        model.replaceAll(with: data, fromSync: true)
        store.synced = synced
        store.save()
        queueLocalChanges()
    }

    /// The family's zone went away: the owner stopped sharing or removed this parent, or iCloud data was reset.
    private func zoneGone(reason: CKDatabase.DatabaseChange.Deletion.Reason) {
        if membership?.role == .owner, reason == .encryptedDataReset {
            // The account's encryption keys were reset: upload everything again.
            store.reset()
            engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: membership!.zoneID))])
            queueLocalChanges()
            return
        }
        stopEngine()
        let wasOwner = membership?.role == .owner
        membership = nil
        store.membership = nil
        store.reset()
        share = nil
        participants = []
        status = .off
        notice = wasOwner
            ? "The family's iCloud data was deleted, so sync is off. Your readers are still on this device."
            : "You're no longer part of the shared family (it was stopped or you were removed). A copy of the readers stays on this device."
    }

    // MARK: Sharing

    private var familyZoneID: CKRecordZone.ID? { membership?.zoneID }

    func loadShare() async {
        guard let container, let zoneID = familyZoneID else { return }
        let db = membership?.role == .owner ? container.privateCloudDatabase : container.sharedCloudDatabase
        do {
            let record = try await db.record(for: CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID))
            share = record as? CKShare
        } catch let e as CKError where e.code == .unknownItem {
            share = nil
        } catch {
            return
        }
        participants = (share?.participants ?? []).filter { $0.role != .owner }
    }

    /// The family's share, made on first use. Only the owner calls this.
    func ensureShare() async throws -> (CKShare, CKContainer) {
        guard let container, let zoneID = familyZoneID, membership?.role == .owner else {
            throw CKError(.notAuthenticated)
        }
        let db = container.privateCloudDatabase
        if let share { return (share, container) }
        _ = try await db.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
        if let existing = try? await db.record(for: CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)) as? CKShare {
            share = existing
            return (existing, container)
        }
        let new = CKShare(recordZoneID: zoneID)
        new[CKShare.SystemFieldKey.title] = "Pagewing family" as CKRecordValue
        new.publicPermission = .none
        let result = try await db.modifyRecords(saving: [new], deleting: [])
        guard case .success(let saved)? = result.saveResults[new.recordID], let savedShare = saved as? CKShare else {
            throw CKError(.internalError)
        }
        share = savedShare
        return (savedShare, container)
    }

    func shareChanged(_ s: CKShare?) {
        share = s
        participants = (s?.participants ?? []).filter { $0.role != .owner }
    }

    func remove(_ participant: CKShare.Participant) async {
        guard let container, let share else { return }
        share.removeParticipant(participant)
        do {
            let result = try await container.privateCloudDatabase.modifyRecords(saving: [share], deleting: [])
            if case .success(let saved)? = result.saveResults[share.recordID] { shareChanged(saved as? CKShare) }
        } catch {
            notice = Self.describe(error)
            await loadShare()
        }
    }

    /// The system handed the app an invite link the parent opened.
    func accept(_ metadata: CKShare.Metadata) {
        guard isAvailable else { return }
        guard let container else {
            queuedMetadata = metadata
            return
        }
        if metadata.participantRole == .owner {
            notice = "That's your own family's invite link. Send it to the other parent so they can join."
            return
        }
        Task {
            do {
                _ = try await container.accept(metadata)
                let zoneID = metadata.share.recordID.zoneID
                if membership?.zoneID == zoneID { await syncNow(); return }
                stopEngine()
                begin(Membership(role: .participant, zoneName: zoneID.zoneName, ownerName: zoneID.ownerName), familyName: "the shared family")
            } catch {
                notice = "Couldn't join the family: \(Self.describe(error))"
            }
        }
    }

    /// The joined parent leaves. A copy of the readers stays on this device.
    func leaveFamily() async {
        guard let container, let m = membership, m.role == .participant else { return }
        do {
            _ = try await container.sharedCloudDatabase.modifyRecordZones(saving: [], deleting: [m.zoneID])
        } catch {
            notice = "Couldn't leave right now: \(Self.describe(error))"
            return
        }
        stopEngine()
        membership = nil
        store.membership = nil
        store.reset()
        status = .off
        notice = "You left the family. A copy of the readers stays on this device and is no longer shared."
    }

    /// Stops syncing this device only; iCloud and other devices keep the family.
    func stopSyncingThisDevice() {
        stopEngine()
        membership = nil
        store.membership = nil
        store.reset()
        share = nil
        participants = []
        status = .off
    }

    // MARK: Text

    static func describe(_ error: Error) -> String {
        guard let ck = error as? CKError else { return error.localizedDescription }
        switch ck.code {
        case .networkUnavailable, .networkFailure: return "No internet connection. Changes are saved here and will sync when you're back online."
        case .notAuthenticated: return "Sign in to iCloud in Settings to sync."
        case .quotaExceeded: return "iCloud storage is full."
        case .serverRejectedRequest, .invalidArguments:
            return "iCloud refused the change. If this is the first TestFlight build with sync, the Pagewing schema may not be deployed to Production yet (see Family & sync help)."
        case .participantMayNeedVerification: return "Open the invite link again and follow the iCloud prompt to confirm your Apple Account."
        case .tooManyParticipants: return "This family has too many people in it."
        case .partialFailure:
            if let first = ck.partialErrorsByItemID?.values.first { return describe(first) }
            return ck.localizedDescription
        default: return ck.localizedDescription
        }
    }

    var statusText: String {
        switch status {
        case .off: return "Off on this device"
        case .unavailable(let why): return why
        case .idle: return "Up to date"
        case .syncing: return "Syncing…"
        case .problem(let why): return why
        }
    }
}


// MARK: - Participants and screenshot mode

extension FamilySyncController {
    struct ParticipantRow: Identifiable {
        var id: String
        var name: String
        var detail: String
        var joined: Bool
        var participant: CKShare.Participant?
    }

    var participantRows: [ParticipantRow] {
        if let demoRows { return demoRows }
        return participants.enumerated().map { i, p in
            let formatter = PersonNameComponentsFormatter()
            let name = p.userIdentity.nameComponents.map { formatter.string(from: $0) }.flatMap { $0.isEmpty ? nil : $0 }
                ?? p.userIdentity.lookupInfo?.emailAddress
                ?? p.userIdentity.lookupInfo?.phoneNumber
                ?? "Invited parent"
            let detail: String
            switch p.acceptanceStatus {
            case .accepted: detail = "Joined"
            case .pending: detail = "Invited, hasn't joined yet"
            case .removed: detail = "Removed"
            default: detail = "Unknown"
            }
            return ParticipantRow(id: "\(i)-\(name)", name: name, detail: detail, joined: p.acceptanceStatus == .accepted, participant: p)
        }
    }

    var ownerName: String? {
        guard let owner = share?.owner.userIdentity.nameComponents else { return nil }
        let s = PersonNameComponentsFormatter().string(from: owner)
        return s.isEmpty ? nil : s
    }

    /// Screenshot mode: a family that is set up and syncing, with no iCloud involved.
    func showDemo(role: Role, rows: [ParticipantRow]) {
        demo = true
        membership = Membership(role: role, zoneName: FamilySync.zoneName, ownerName: CKCurrentUserDefaultName)
        status = .idle
        lastSync = Date().addingTimeInterval(-45)
        account = .available
        demoRows = rows
    }

    /// Screenshot mode: a device that hasn't joined a family yet.
    func demoSignedOut() {
        membership = nil
        status = .off
        lastSync = nil
    }
}

/// CKSyncEngine calls this off the main actor; everything is handed to the controller on the main actor.
private final class EngineDelegate: CKSyncEngineDelegate, @unchecked Sendable {
    weak var controller: FamilySyncController?

    init(controller: FamilySyncController) {
        self.controller = controller
    }

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        await MainActor.run { controller?.handle(event) }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let scope = context.options.scope
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        guard !changes.isEmpty else { return nil }
        let snapshot: (items: [String: Data], fields: [String: Data])? = await MainActor.run {
            guard let c = controller else { return nil }
            return c.snapshotForUpload()
        }
        guard let snapshot else { return nil }
        var missing: [CKSyncEngine.PendingRecordZoneChange] = []
        for case .saveRecord(let id) in changes where snapshot.items[id.recordName] == nil { missing.append(.saveRecord(id)) }
        if !missing.isEmpty { syncEngine.state.remove(pendingRecordZoneChanges: missing) }
        let ready = changes.filter { !missing.contains($0) }
        guard !ready.isEmpty else { return nil }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: ready) { id in
            guard let payload = snapshot.items[id.recordName] else { return nil }
            let record = snapshot.fields[id.recordName].flatMap(SyncStateStore.record(fromSystemFields:))
                ?? CKRecord(recordType: FamilySync.recordType, recordID: id)
            record.encryptedValues[FamilySyncController.payloadKey] = payload
            return record
        }
    }
}

extension FamilySyncController {
    fileprivate func snapshotForUpload() -> (items: [String: Data], fields: [String: Data]) {
        (FamilySync.items(model.data), store.systemFields)
    }
}

/// What sync keeps beside the family file: the engine's state, the body iCloud last had for each
/// record (the common base for merges), and CloudKit's change tags.
struct SyncStateStore {
    struct Saved: Codable {
        var membership: FamilySyncController.Membership?
        var engineState: CKSyncEngine.State.Serialization?
        var synced: [String: Data] = [:]
        var systemFields: [String: Data] = [:]
        var lastSync: Date?
    }

    let directory: URL
    private var saved: Saved

    static func defaultDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pagewing/Sync", isDirectory: true)
    }

    init(directory: URL) {
        self.directory = directory
        let url = directory.appendingPathComponent("state.json")
        saved = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
    }

    var membership: FamilySyncController.Membership? {
        get { saved.membership }
        set { saved.membership = newValue; save() }
    }

    var engineState: CKSyncEngine.State.Serialization? {
        get { saved.engineState }
        set { saved.engineState = newValue; save() }
    }

    var synced: [String: Data] {
        get { saved.synced }
        set { saved.synced = newValue }
    }

    var systemFields: [String: Data] { saved.systemFields }

    var lastSync: Date? {
        get { saved.lastSync }
        set { saved.lastSync = newValue; save() }
    }

    mutating func setSystemFields(_ record: CKRecord) {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        saved.systemFields[record.recordID.recordName] = coder.encodedData
    }

    mutating func removeSystemFields(_ name: String) {
        saved.systemFields[name] = nil
    }

    static func record(fromSystemFields data: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        let record = CKRecord(coder: coder)
        coder.finishDecoding()
        return record
    }

    /// Forgets everything about the current zone (keeps the device's family file).
    mutating func reset() {
        saved.engineState = nil
        saved.synced = [:]
        saved.systemFields = [:]
        save()
    }

    func save() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to: directory.appendingPathComponent("state.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // This device's readers, waiting to be folded into a family being joined.
    private var adoptURL: URL { directory.appendingPathComponent("joining.json") }

    func saveAdopt(_ data: FamilyData) {
        try? FamilyStore(url: adoptURL).save(data)
    }

    func loadAdopt() -> FamilyData? {
        FileManager.default.fileExists(atPath: adoptURL.path) ? FamilyStore(url: adoptURL).load() : nil
    }

    func clearAdopt() {
        try? FileManager.default.removeItem(at: adoptURL)
    }

    /// A copy of readers left out when joining a family, just in case.
    func saveBackup(_ data: FamilyData) {
        let stamp = Int(Date().timeIntervalSince1970)
        try? FamilyStore(url: directory.appendingPathComponent("left-out-\(stamp).json")).save(data)
    }
}
