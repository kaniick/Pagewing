import SwiftUI
import PagewingCore

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var activeChild: UUID?
    @State private var showParentGate = false
    @State private var showParentArea = false
    @State private var showSetup = false
    @State private var showJoin = false

    var body: some View {
        NavigationStack {
            Group {
                if model.children.isEmpty {
                    WelcomeView(onStart: { showSetup = true }, onJoin: { showJoin = true })
                } else {
                    ProfilePickerView(onPick: { activeChild = $0 }, onParents: { showParentGate = true })
                }
            }
            .navigationDestination(item: $activeChild) { id in
                ChildHomeView(childID: id, onParents: { showParentGate = true })
            }
        }
        .pwTheme(model.theme(for: activeChild))
        .sheet(isPresented: $showParentGate) {
            ParentGateView(mode: ParentPIN.isSet ? .verify : .create) {
                showParentGate = false
                showParentArea = true
            }
            .pwTheme(.lagoon)
        }
        .fullScreenCover(isPresented: $showParentArea) {
            ParentHomeView().pwTheme(.lagoon)
        }
        .fullScreenCover(isPresented: $showSetup) {
            FirstRunSetupView().pwTheme(.lagoon)
        }
        .sheet(isPresented: $showJoin) {
            JoinFamilyView().pwTheme(.lagoon)
        }
        .syncPrompts()
    }
}

struct WelcomeView: View {
    @Environment(\.pw) private var pw
    let onStart: () -> Void
    var onJoin: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(spacing: PWSpace.xl) {
                PWLogoMark(size: 104).shadow(color: pw.primary.opacity(0.25), radius: 14, y: 6).padding(.top, 40)
                Image("Wordmark").resizable().scaledToFit().frame(height: 44).accessibilityLabel("Pagewing")
                Text("Read stories out loud, answer a few questions, and earn screen time, pocket money, stars and trophies.")
                    .font(PWFont.ui(18, .regular, relativeTo: .title3))
                    .foregroundStyle(pw.inkSoft)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                PWCard {
                    VStack(alignment: .leading, spacing: PWSpace.l) {
                        feature("waveform", "Words light up as you read, using speech recognition that stays on this device.")
                        feature("books.vertical.fill", "63 stories across 12 levels, ages 4 to 16, plus stories written just for your child.")
                        feature("lock.fill", "A parent PIN protects rewards and settings.")
                        feature("hand.raised.fill", "No accounts, ads or tracking. Voices are never recorded.")
                        feature("icloud.fill", "Both parents' iPhones and iPads stay in sync through your own iCloud.")
                    }
                }
                .padding(.horizontal)
                VStack(spacing: PWSpace.m) {
                    Button("Set up a new family", action: onStart)
                        .buttonStyle(PWButtonStyle())
                    Button("Join a family", action: onJoin)
                        .buttonStyle(PWButtonStyle(kind: .secondary))
                    Text("Joining shares the same readers, stars and screen time with the other parent's iPhone and iPad through iCloud.")
                        .font(PWFont.caption)
                        .foregroundStyle(pw.inkSoft)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal)
                .padding(.bottom, 40)
            }
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .background(PWBackground())
    }

    private func feature(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: PWSpace.m) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(pw.tintInk)
                .frame(width: 34, height: 34)
                .background(pw.tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(text).font(PWFont.body).foregroundStyle(pw.ink).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// First launch: a parent sets a PIN, then adds the first child.
struct FirstRunSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @State private var pinDone = ParentPIN.isSet

    var body: some View {
        if pinDone {
            NavigationStack {
                ChildEditorView(child: nil) { child in
                    model.upsert(child)
                    // A new family syncs from the start, so the other parent can be invited later.
                    if model.sync.isAvailable, model.sync.membership == nil {
                        Task { await model.sync.setUpFamily() }
                    }
                    dismiss()
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
            }
        } else {
            ParentGateView(mode: .create) { pinDone = true }
        }
    }
}

struct ProfilePickerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.pw) private var pw
    let onPick: (UUID) -> Void
    let onParents: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: PWSpace.xl) {
                HStack {
                    PWLogoMark(size: 40)
                    Image("Wordmark").resizable().scaledToFit().frame(height: 24).accessibilityHidden(true)
                    Spacer()
                    Button(action: onParents) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(pw.ink)
                            .frame(width: 44, height: 44)
                            .background(pw.surface, in: Circle())
                            .overlay(Circle().strokeBorder(pw.border))
                    }
                    .accessibilityLabel("Parents")
                }
                VStack(spacing: 6) {
                    Text("Who’s reading?").font(PWFont.hero).foregroundStyle(pw.ink)
                    Text("Tap your name to see your stories").font(PWFont.callout).foregroundStyle(pw.inkSoft)
                }
                .padding(.top, PWSpace.s)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 230), spacing: PWSpace.l)], spacing: PWSpace.l) {
                    ForEach(model.children) { child in
                        let t = PWTheme.named(child.theme)
                        let stats = model.stats(for: child)
                        Button { onPick(child.id) } label: {
                            VStack(spacing: 10) {
                                AvatarBadge(child: child, size: 96)
                                Text(child.firstName).font(PWFont.title2).foregroundStyle(pw.ink)
                                PWChip(text: "Level \(child.level) · \(Level.number(child.level).name)")
                                HStack(spacing: 4) {
                                    Image(systemName: "star.fill").foregroundStyle(pw.accent)
                                    Text("\(stats.totalStars)").font(PWFont.subhead).foregroundStyle(pw.inkSoft)
                                    Circle().fill(t.primary).frame(width: 10, height: 10).padding(.leading, 8)
                                    Text(child.theme.label).font(PWFont.caption).foregroundStyle(pw.inkSoft)
                                }
                            }
                            .padding(.vertical, PWSpace.xl)
                            .frame(maxWidth: .infinity)
                            .background(pw.surface, in: RoundedRectangle(cornerRadius: PWRadius.card + 4, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: PWRadius.card + 4, style: .continuous).strokeBorder(pw.border))
                            .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(child.firstName), level \(child.level)")
                    }
                }
            }
            .padding()
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(PWBackground())
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// Renders one screen with demo data for simulator screenshots (Debug builds, `-PWScreen`).
struct DemoRootView: View {
    @Environment(AppModel.self) private var model
    let screen: DemoMode.Screen

    var body: some View {
        let ava = model.children.first!
        let story = DemoMode.readerStory(in: model)!
        Group {
            switch screen {
            case .library, .night:
                NavigationStack { ChildHomeView(childID: ava.id, onParents: {}) }
            case .practice:
                NavigationStack { ChildHomeView(childID: ava.id, onParents: {}, startTab: .practice) }
            case .skip:
                ReaderView(story: story, childID: ava.id, demo: .skip)
            case .trade:
                ReaderView(story: story, childID: ava.id, demo: .trade)
            case .skipsettings, .spellsettings:
                NavigationStack { SkipPracticeParentView(childID: ava.id, demoScrollToSpelling: screen == .spellsettings) }
            case .spell, .spelldone:
                let word = model.practiceList(for: ava.id).first { $0.word == "the" }!
                PracticeSessionView(childID: ava.id, only: nil,
                                    demo: .init(word: word, child: ava, step: screen == .spell ? .spell : .done))
            case .reading:
                ReaderView(story: story, childID: ava.id, demo: .reading)
            case .listening:
                ReaderView(story: story, childID: ava.id, demo: .listening)
            case .listensettings:
                NavigationStack { ListeningParentView(childID: ava.id) }
            case .screentime:
                ScreenTimeSheet(childID: ava.id, reason: "Great reading week", giver: "Mom")
            case .screentimeledger:
                NavigationStack { ScreenTimeHistoryView(childID: ava.id) }
            case .screentimetoast:
                NavigationStack { ChildHomeView(childID: ava.id, onParents: {}) }
            case .quiz:
                ReaderView(story: story, childID: ava.id, demo: .quiz)
            case .complete:
                ReaderView(story: story, childID: ava.id, demo: .complete)
            case .trophies:
                TrophiesView(childID: ava.id)
            case .avatar:
                AvatarPickerView(childID: ava.id)
            case .parent:
                ParentHomeView()
            case .profiles:
                NavigationStack { ProfilePickerView(onPick: { _ in }, onParents: {}) }
            case .familysync, .familysyncjoined:
                NavigationStack { FamilySyncView() }
            case .invite:
                InviteParentSheet()
            case .welcome:
                NavigationStack { WelcomeView(onStart: {}, onJoin: {}) }
            case .join:
                JoinFamilyView()
            }
        }
        .pwTheme(screen == .parent || screen == .profiles || [.skipsettings, .spellsettings, .listensettings, .screentime, .screentimeledger, .familysync, .familysyncjoined, .invite, .welcome, .join].contains(screen) ? .lagoon : model.theme(for: ava.id))
    }
}
