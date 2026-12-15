import CloudKit
import PagewingCore
import SwiftUI
import UIKit

/// Parent area: Family & sync. Status, iCloud check, inviting the other parent, and leaving.
struct FamilySyncView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.pw) private var pw
    @State private var inviting = false
    @State private var confirmLeave = false
    @State private var confirmStop = false
    @State private var removing: FamilySyncController.ParticipantRow?
    @State private var working = false
    /// Screenshot mode: open the invite sheet straight away.
    var demoInvite = false

    private var sync: FamilySyncController { model.sync }
    private var usable: Bool { sync.isAvailable || sync.demo }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: statusIcon)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(statusColor)
                        .frame(width: 44, height: 44)
                        .background(statusColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(headline).font(PWFont.headline).foregroundStyle(pw.ink)
                        Text(sync.statusText).font(PWFont.caption).foregroundStyle(pw.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                        if let last = sync.lastSync, sync.membership != nil {
                            Text("Last synced \(last.formatted(.relative(presentation: .named)))")
                                .font(PWFont.caption).foregroundStyle(pw.inkSoft)
                        }
                    }
                }
                .padding(.vertical, 4)
                if sync.membership != nil {
                    Button {
                        Task { working = true; await sync.syncNow(); working = false }
                    } label: {
                        Label(working ? "Syncing…" : "Sync now", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(working)
                }
            }

            if usable {
                Section {
                    if let help = sync.accountHelp {
                        Label(help, systemImage: "exclamationmark.icloud").foregroundStyle(pw.danger)
                    } else if sync.account == .available {
                        Label("Signed in to iCloud", systemImage: "checkmark.icloud")
                    } else {
                        Label("Checking iCloud…", systemImage: "icloud")
                    }
                    Button("Check again") { Task { await sync.refreshAccount() } }
                } header: {
                    Text("iCloud on this device")
                }
            }

            if !usable {
                Section {
                    Text("Family sync needs a one-time iCloud setup for Pagewing in Apple's developer website. Until then, everything stays on this device as before.")
                        .font(.footnote)
                }
            } else if let m = sync.membership {
                if m.role == .owner {
                    Section {
                        Button {
                            inviting = true
                        } label: {
                            Label("Invite a parent", systemImage: "person.badge.plus")
                        }
                        ForEach(sync.participantRows) { row in
                            HStack {
                                Image(systemName: row.joined ? "person.crop.circle.fill.badge.checkmark" : "person.crop.circle.badge.clock")
                                    .foregroundStyle(row.joined ? pw.success : pw.inkSoft)
                                VStack(alignment: .leading) {
                                    Text(row.name)
                                    Text(row.detail).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Remove", role: .destructive) { removing = row }
                                    .buttonStyle(.borderless)
                                    .font(.footnote)
                            }
                        }
                    } header: {
                        Text("Parents in this family")
                    } footer: {
                        Text("Invite the other parent with their own Apple Account. Their iPhone and iPad then share the same readers, stars, practice words and screen time. Your other devices signed in to your Apple Account join by themselves.")
                    }
                    Section {
                        Button("Stop syncing this device", role: .destructive) { confirmStop = true }
                    } footer: {
                        Text("Keeps the family in iCloud and on your other devices. This device keeps its copy.")
                    }
                } else {
                    Section {
                        LabeledContent("Shared by", value: sync.ownerName ?? "The parent who set it up")
                        Button("Leave family", role: .destructive) { confirmLeave = true }
                    } header: {
                        Text("Family")
                    } footer: {
                        Text("Leaving stops sharing with this Apple Account on all its devices. A copy of the readers stays on this device.")
                    }
                }
            } else {
                Section {
                    Button {
                        Task { working = true; await sync.setUpFamily(); working = false }
                    } label: {
                        Label("Turn on family sync", systemImage: "icloud.and.arrow.up")
                    }
                    .disabled(working || sync.account != .available)
                } header: {
                    Text("Set up a new family")
                } footer: {
                    Text("Copies this device's readers and their progress into your iCloud. Then invite the other parent.")
                }
                Section {
                    Text("Open the invite link the other parent sent you on this device. Signed in with the same Apple Account as a device that already syncs? Pagewing finds the family by itself.")
                        .font(.footnote)
                    Button("Look for my family") { Task { await sync.findExistingFamily() } }
                        .disabled(sync.account != .available)
                } header: {
                    Text("Join a family")
                }
            }

            Section("Privacy") {
                Label("Stored only in your family's own iCloud. There's no Pagewing server.", systemImage: "lock.icloud")
                Label("Names, progress and rewards are saved in encrypted iCloud fields.", systemImage: "key.fill")
                Label("Voices are never recorded, so they're never synced.", systemImage: "waveform.badge.mic")
                Label("Each device keeps its own parent PIN and AI story key.", systemImage: "iphone")
            }
            .font(.footnote)
        }
        .pwList()
        .navigationTitle("Family & sync")
        .onAppear {
            if demoInvite { inviting = true }
            if sync.membership?.role == .owner { Task { await sync.loadShare() } }
        }
        .sheet(isPresented: $inviting) {
            InviteParentSheet()
        }
        .confirmationDialog("Leave the family?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave family", role: .destructive) { Task { await sync.leaveFamily() } }
        } message: {
            Text("This device stops sharing. Its copy of the readers stays here.")
        }
        .confirmationDialog("Stop syncing this device?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Stop syncing", role: .destructive) { sync.stopSyncingThisDevice() }
        }
        .confirmationDialog("Remove \(removing?.name ?? "this parent")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                if let p = removing?.participant { Task { await sync.remove(p) } }
                removing = nil
            }
        } message: {
            Text("They stop seeing and changing the family. Their devices keep a copy of what they had.")
        }
    }

    private var headline: String {
        guard usable else { return "Family sync isn't set up yet" }
        switch sync.membership?.role {
        case .owner?: return sync.participantRows.contains(where: \.joined) ? "Syncing with your family" : "Syncing across your devices"
        case .participant?: return "Syncing with your family"
        case nil: return "Family sync is off"
        }
    }

    private var statusIcon: String {
        switch sync.status {
        case .idle: return "checkmark.icloud.fill"
        case .syncing: return "arrow.triangle.2.circlepath.icloud.fill"
        case .problem: return "exclamationmark.icloud.fill"
        case .off, .unavailable: return "icloud.slash.fill"
        }
    }

    private var statusColor: Color {
        switch sync.status {
        case .idle: return pw.success
        case .syncing: return pw.primary
        case .problem: return pw.danger
        case .off, .unavailable: return pw.inkSoft
        }
    }
}

/// Explains the invite, then hands over to Apple's share sheet (Messages, Mail, copy link…).
struct InviteParentSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.pw) private var pw
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    @State private var working = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: PWSpace.l) {
                    HStack {
                        Spacer()
                        Image(systemName: "person.2.circle.fill")
                            .font(.system(size: 64))
                            .foregroundStyle(pw.primary)
                        Spacer()
                    }
                    Text("Invite the other parent")
                        .font(PWFont.title2).foregroundStyle(pw.ink)
                    Text("They join with their own Apple Account. Every iPhone and iPad in the family then shows the same readers, stars, trophies, practice words and screen time.")
                        .font(PWFont.body).foregroundStyle(pw.inkSoft)
                    PWCard {
                        VStack(alignment: .leading, spacing: PWSpace.m) {
                            step(1, "Tap Send invite and pick Messages or Mail (or copy the link).")
                            step(2, "On their iPhone or iPad, they install Pagewing from TestFlight and open it once.")
                            step(3, "They tap the link and then Open. Pagewing joins the family.")
                            step(4, "Their other devices with the same Apple Account join by themselves.")
                        }
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(pw.danger).font(.footnote)
                    }
                    Button {
                        send()
                    } label: {
                        Label(working ? "Preparing…" : "Send invite", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PWButtonStyle())
                    .disabled(working)
                    Text("Only people you invite can join. You can remove them at any time in Family & sync.")
                        .font(.footnote).foregroundStyle(pw.inkSoft)
                }
                .padding()
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(PWBackground())
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: PWSpace.m) {
            Text("\(n)")
                .font(PWFont.headline)
                .foregroundStyle(pw.onPrimary)
                .frame(width: 28, height: 28)
                .background(pw.primary, in: Circle())
            Text(text).font(PWFont.body).foregroundStyle(pw.ink).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func send() {
        let sync: FamilySyncController = model.sync
        guard !sync.demo else { return }
        working = true
        error = nil
        Task {
            do {
                let (share, container) = try await sync.ensureShare()
                working = false
                CloudSharePresenter.present(share: share, container: container) { sync.shareChanged($0) }
            } catch {
                working = false
                self.error = FamilySyncController.describe(error)
            }
        }
    }
}

/// Apple's UICloudSharingController, presented from the top view controller (it can't live inside a SwiftUI sheet).
@MainActor
enum CloudSharePresenter {
    private static var delegate: ShareDelegate?

    static func present(share: CKShare, container: CKContainer, onChange: @escaping (CKShare?) -> Void) {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        let d = ShareDelegate(onChange: onChange)
        delegate = d
        controller.delegate = d
        guard let top = topViewController() else { return }
        if let pop = controller.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        top.present(controller, animated: true)
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }

    final class ShareDelegate: NSObject, UICloudSharingControllerDelegate {
        let onChange: (CKShare?) -> Void
        init(onChange: @escaping (CKShare?) -> Void) { self.onChange = onChange }

        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
            onChange(csc.share)
        }

        func itemTitle(for csc: UICloudSharingController) -> String? { "Pagewing family" }

        func itemThumbnailData(for csc: UICloudSharingController) -> Data? {
            UIImage(named: "LogoMark")?.pngData()
        }

        func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) { onChange(csc.share) }

        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) { onChange(nil) }
    }
}

/// First launch on a device: join the family the other parent set up.
struct JoinFamilyView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.pw) private var pw
    @Environment(\.dismiss) private var dismiss
    @State private var looking = false
    @State private var lookedOnce = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: PWSpace.l) {
                    Text("Join your family")
                        .font(PWFont.title2).foregroundStyle(pw.ink)
                    PWCard {
                        VStack(alignment: .leading, spacing: PWSpace.m) {
                            Label("Other parent's device", systemImage: "person.2.fill").font(PWFont.headline).foregroundStyle(pw.ink)
                            Text("On the iPhone or iPad that already has your kids, open Parent area › Family & sync › Invite a parent, and send the invite to this device's Apple Account.")
                                .font(PWFont.body).foregroundStyle(pw.inkSoft)
                            Text("Then tap the link here and choose Open. Pagewing joins the family by itself.")
                                .font(PWFont.body).foregroundStyle(pw.inkSoft)
                        }
                    }
                    PWCard {
                        VStack(alignment: .leading, spacing: PWSpace.m) {
                            Label("Same Apple Account", systemImage: "icloud.fill").font(PWFont.headline).foregroundStyle(pw.ink)
                            Text("If this device uses the same Apple Account as one that already syncs (or you already opened the invite on another of your devices), tap below.")
                                .font(PWFont.body).foregroundStyle(pw.inkSoft)
                            Button {
                                Task {
                                    looking = true
                                    await model.sync.refreshAccount()
                                    await model.sync.findExistingFamily()
                                    looking = false
                                    lookedOnce = true
                                }
                            } label: {
                                Label(looking ? "Looking…" : "Look for my family", systemImage: "magnifyingglass")
                            }
                            .buttonStyle(PWButtonStyle(kind: .secondary))
                            .disabled(looking || !(model.sync.isAvailable || model.sync.demo))
                        }
                    }
                    if let help = model.sync.accountHelp {
                        Label(help, systemImage: "exclamationmark.icloud").font(.footnote).foregroundStyle(pw.danger)
                    } else if !model.sync.isAvailable && !model.sync.demo {
                        Text(FamilySyncController.notInThisBuild).font(.footnote).foregroundStyle(pw.inkSoft)
                    } else if lookedOnce && model.sync.membership == nil && model.sync.joinChoice == nil {
                        Text("No family found for this Apple Account yet. Open the invite link, or check that this device is signed in to iCloud.")
                            .font(.footnote).foregroundStyle(pw.inkSoft)
                    }
                }
                .padding()
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(PWBackground())
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .onChange(of: model.sync.membership) { _, m in if m != nil { dismiss() } }
        }
    }
}

/// Asks what to do with this device's readers when it joins a family. Attach once near the root.
struct SyncPrompts: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        let sync: FamilySyncController = model.sync
        content
            .confirmationDialog(
                "Join \(sync.joinChoice?.familyName ?? "the family")",
                isPresented: Binding(get: { sync.joinChoice != nil }, set: { if !$0 && sync.joinChoice != nil { sync.cancelJoin() } }),
                titleVisibility: .visible
            ) {
                Button("Merge (recommended)") { sync.resolveJoin(merge: true) }
                Button("Use only the family's readers", role: .destructive) { sync.resolveJoin(merge: false) }
                Button("Not now", role: .cancel) { sync.cancelJoin() }
            } message: {
                Text("This device already has \(ListFormatter.localizedString(byJoining: sync.joinChoice?.childNames ?? [])). Merge adds their stories, stars, skips, practice words and screen time to the family; readers with the same name become one, nothing is counted twice.")
            }
            .alert("Family sync", isPresented: Binding(get: { sync.notice != nil }, set: { if !$0 { sync.notice = nil } })) {
                Button("OK") { sync.notice = nil }
            } message: {
                Text(sync.notice ?? "")
            }
    }
}

extension View {
    func syncPrompts() -> some View { modifier(SyncPrompts()) }
}
