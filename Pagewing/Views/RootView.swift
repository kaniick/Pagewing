import SwiftUI
import PagewingCore

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var activeChild: UUID?
    @State private var showParentGate = false
    @State private var showParentArea = false
    @State private var showSetup = false

    var body: some View {
        NavigationStack {
            Group {
                if model.children.isEmpty {
                    WelcomeView { showSetup = true }
                } else {
                    ProfilePickerView(onPick: { activeChild = $0 }, onParents: { showParentGate = true })
                }
            }
            .navigationDestination(item: $activeChild) { id in
                ChildHomeView(childID: id)
            }
        }
        .sheet(isPresented: $showParentGate) {
            ParentGateView(mode: ParentPIN.isSet ? .verify : .create) {
                showParentGate = false
                showParentArea = true
            }
        }
        .fullScreenCover(isPresented: $showParentArea) {
            ParentHomeView()
        }
        .fullScreenCover(isPresented: $showSetup) {
            FirstRunSetupView()
        }
        .tint(Theme.accent)
    }
}

struct WelcomeView: View {
    let onStart: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Text("🪽").font(.system(size: 90)).padding(.top, 40)
                Text("Pagewing")
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                Text("Read stories out loud, answer a few questions, and earn screen time, pocket money, stars and trophies.")
                    .font(.system(.title3, design: .rounded))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
                VStack(alignment: .leading, spacing: 14) {
                    Label("Words light up as you read, using speech recognition that stays on this device.", systemImage: "waveform")
                    Label("63 stories across 12 levels, ages 4 to 16, plus stories written just for your child.", systemImage: "books.vertical")
                    Label("A parent PIN protects rewards and settings.", systemImage: "lock.fill")
                    Label("No accounts, ads or tracking. Voices are never recorded.", systemImage: "hand.raised.fill")
                }
                .font(.system(.body, design: .rounded))
                .padding()
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
                .padding(.horizontal)
                Button("Grown-up setup", action: onStart)
                    .buttonStyle(BigButtonStyle())
                    .padding(.bottom, 40)
            }
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.paper.ignoresSafeArea())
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
    let onPick: (UUID) -> Void
    let onParents: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                Text("Who’s reading?")
                    .font(.system(size: 38, weight: .heavy, design: .rounded))
                    .padding(.top, 30)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 20)], spacing: 20) {
                    ForEach(model.children) { child in
                        Button { onPick(child.id) } label: {
                            VStack(spacing: 10) {
                                Text(child.avatar).font(.system(size: 64))
                                    .frame(width: 110, height: 110)
                                    .background(Circle().fill(Theme.sun.opacity(0.25)))
                                Text(child.firstName)
                                    .font(.system(.title2, design: .rounded, weight: .bold))
                                    .foregroundStyle(.primary)
                                Text(Level.number(child.level).title)
                                    .font(.system(.footnote, design: .rounded))
                                    .foregroundStyle(.secondary)
                            }
                            .padding()
                            .frame(maxWidth: .infinity)
                            .background(.background, in: RoundedRectangle(cornerRadius: 24))
                            .shadow(color: .black.opacity(0.08), radius: 8, y: 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.paper.ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onParents) {
                    Label("Parents", systemImage: "lock.fill")
                }
            }
        }
    }
}
