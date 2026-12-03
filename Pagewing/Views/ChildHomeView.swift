import SwiftUI
import PagewingCore

struct ChildHomeView: View {
    @Environment(AppModel.self) private var model
    let childID: UUID
    @State private var reading: Story?
    @State private var showTrophies = false
    @State private var showAvatars = false

    var body: some View {
        if let child = model.child(childID) {
            content(child)
        } else {
            ContentUnavailableView("Reader not found", systemImage: "person.crop.circle.badge.questionmark")
        }
    }

    @ViewBuilder
    private func content(_ child: ChildProfile) -> some View {
        let stats = model.stats(for: child)
        let shelf = model.shelf(for: child)
        let made = shelf.filter(\.isGenerated)
        let bundled = shelf.filter { !$0.isGenerated }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header(child, stats: stats)
                if !made.isEmpty {
                    section(title: "Made for \(child.firstName)", subtitle: "Stories written just for you", stories: made, child: child)
                }
                ForEach(Array(Set(bundled.map(\.level))).sorted(by: >), id: \.self) { level in
                    let lv = Level.number(level)
                    section(title: "\(lv.emoji) \(lv.title)",
                            subtitle: level == child.level ? "Your level" : "Earlier level",
                            stories: bundled.filter { $0.level == level }, child: child)
                }
                if child.level < Level.count {
                    let next = Level.number(child.level + 1)
                    HStack {
                        Image(systemName: "lock.fill")
                        Text("\(next.title) unlocks when you level up")
                    }
                    .font(.system(.callout, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
                }
            }
            .padding(.vertical)
            .frame(maxWidth: 1000)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.paper.ignoresSafeArea())
        .navigationTitle(child.firstName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showAvatars = true } label: { Label("Avatar", systemImage: "face.smiling") }
                Button { showTrophies = true } label: { Label("Trophies", systemImage: "trophy.fill") }
            }
        }
        .fullScreenCover(item: $reading) { story in
            ReaderView(story: story, childID: child.id)
        }
        .sheet(isPresented: $showTrophies) { TrophiesView(childID: child.id) }
        .sheet(isPresented: $showAvatars) { AvatarPickerView(childID: child.id) }
    }

    private func header(_ child: ChildProfile, stats: ReaderStats) -> some View {
        let progress = model.levelProgress(for: child)
        let balance = model.balance(for: child.id)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Text(child.avatar).font(.system(size: 56))
                    .frame(width: 84, height: 84)
                    .background(Circle().fill(Theme.sun.opacity(0.3)))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Hi, \(child.firstName)!")
                        .font(.system(.title, design: .rounded, weight: .heavy))
                    Text("\(Level.number(child.level).emoji) \(Level.number(child.level).title)")
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            if child.level < Level.count && !child.levelLocked {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: Double(progress.done), total: Double(max(progress.needed, 1)))
                        .tint(Theme.leaf)
                    Text("\(progress.done) of \(progress.needed) stories with 2+ stars to level up")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    chip("⭐️", "\(stats.totalStars) stars")
                    chip("✨", "\(stats.xp) XP")
                    chip("🔥", "\(stats.currentStreak)-day streak")
                    if child.rewards.screenTimeEnabled {
                        chip("📱", RewardEngine.formatMinutes(balance.minutes) + " earned")
                    }
                    if child.rewards.moneyEnabled {
                        chip("🪙", RewardEngine.formatMoney(cents: balance.cents, currencyCode: child.rewards.currencyCode) + " earned")
                    }
                }
            }
        }
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 24))
        .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
        .padding(.horizontal)
    }

    private func chip(_ emoji: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            Text(emoji)
            Text(text).font(.system(.subheadline, design: .rounded, weight: .semibold))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.sun.opacity(0.18), in: Capsule())
    }

    private func section(title: String, subtitle: String, stories: [Story], child: ChildProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(.title2, design: .rounded, weight: .bold))
                Text(subtitle).font(.system(.subheadline, design: .rounded)).foregroundStyle(.secondary)
            }
            .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    ForEach(stories) { story in
                        Button { reading = story } label: {
                            StoryCard(story: story, stars: model.bestStars(storyID: story.id, childID: child.id))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 6)
            }
        }
    }
}

struct StoryCard: View {
    let story: Story
    let stars: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CoverArt(story: story, height: 130)
            Text(story.title)
                .font(.system(.headline, design: .rounded))
                .lineLimit(2, reservesSpace: true)
            HStack {
                Text(story.genre.label)
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color(hex: story.color).opacity(0.18), in: Capsule())
                Spacer()
                if let stars { StarsView(count: stars, size: 12) }
            }
        }
        .frame(width: 200)
        .padding(10)
        .background(.background, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.07), radius: 6, y: 3)
        .accessibilityElement(children: .combine)
    }
}

struct TrophiesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let childID: UUID

    var body: some View {
        NavigationStack {
            if let child = model.child(childID) {
                let stats = model.stats(for: child)
                List(Trophy.all) { trophy in
                    let earned = trophy.isEarned(stats)
                    HStack(spacing: 14) {
                        Text(trophy.emoji).font(.system(size: 36))
                            .grayscale(earned ? 0 : 1).opacity(earned ? 1 : 0.35)
                        VStack(alignment: .leading) {
                            Text(trophy.name).font(.system(.headline, design: .rounded))
                            Text(trophy.detail).font(.system(.subheadline, design: .rounded)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if earned { Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.leaf) }
                    }
                }
                .navigationTitle("Trophies")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
        }
    }
}

struct AvatarPickerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let childID: UUID

    var body: some View {
        NavigationStack {
            if let child = model.child(childID) {
                let xp = model.stats(for: child).xp
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 16)], spacing: 16) {
                        ForEach(Avatar.all) { avatar in
                            let unlocked = avatar.xpNeeded <= xp
                            Button {
                                model.setAvatar(avatar.emoji, for: childID)
                                dismiss()
                            } label: {
                                VStack(spacing: 4) {
                                    Text(avatar.emoji).font(.system(size: 48))
                                        .grayscale(unlocked ? 0 : 1).opacity(unlocked ? 1 : 0.3)
                                    Text(unlocked ? avatar.name : "\(avatar.xpNeeded) XP")
                                        .font(.system(.caption, design: .rounded, weight: .semibold))
                                        .foregroundStyle(unlocked ? .primary : .secondary)
                                }
                                .frame(width: 96, height: 96)
                                .background(RoundedRectangle(cornerRadius: 18)
                                    .stroke(child.avatar == avatar.emoji ? Theme.accent : .clear, lineWidth: 3))
                            }
                            .buttonStyle(.plain)
                            .disabled(!unlocked)
                        }
                    }
                    .padding()
                    Text("You have \(xp) XP. Read more stories to unlock new friends!")
                        .font(.system(.callout, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .navigationTitle("Pick your avatar")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
        }
    }
}
