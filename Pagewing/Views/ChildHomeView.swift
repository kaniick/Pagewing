import SwiftUI
import PagewingCore

struct ChildHomeView: View {
    enum Shelf: Hashable { case mine, earlier, read, practice }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    let childID: UUID
    var onParents: () -> Void = {}
    var startTab: Shelf?
    @State private var reading: Story?
    @State private var practice: PracticeRequest?
    @State private var showTrophies = false
    @State private var showLooks = false
    @State private var shelfTab: Shelf = .mine
    @State private var celebrated = false

    var body: some View {
        if let child = model.child(childID) {
            let theme = PWTheme.named(child.theme)
            content(child)
                .pwTheme(theme)
                .fullScreenCover(item: $reading) { story in
                    ReaderView(story: story, childID: child.id).pwTheme(model.theme(for: child.id))
                }
                .fullScreenCover(item: $practice) { req in
                    PracticeSessionView(childID: child.id, only: req.words).pwTheme(theme)
                }
                .onAppear { if let startTab { shelfTab = startTab } }
                .sheet(isPresented: $showTrophies) { TrophiesView(childID: child.id).pwTheme(theme) }
                .sheet(isPresented: $showLooks) { AvatarPickerView(childID: child.id).pwTheme(theme) }
                .overlay {
                    // A parent gave screen time by hand: celebrate once, the next time the child opens their profile.
                    let gifts = model.unseenGifts(for: child.id)
                    if !gifts.isEmpty && !celebrated {
                        ScreenTimeCelebration(gifts: gifts, balanceMinutes: max(0, model.balance(for: child.id).minutes)) {
                            celebrated = true
                            model.markGiftsSeen(for: child.id)
                        }
                        .pwTheme(theme)
                        .transition(.opacity)
                    }
                }
        } else {
            ContentUnavailableView("Reader not found", systemImage: "person.crop.circle.badge.questionmark")
        }
    }

    @ViewBuilder
    private func content(_ child: ChildProfile) -> some View {
        let shelf = model.shelf(for: child)
        let made = shelf.filter(\.isGenerated)
        let mine = shelf.filter { !$0.isGenerated && $0.level == child.level }
        let earlier = shelf.filter { !$0.isGenerated && $0.level < child.level }
        let read = shelf.filter { model.isRead(storyID: $0.id, childID: child.id) }
        let toPractise = model.practiceList(for: child.id).filter { !$0.isMastered }.count
        ScrollView {
            VStack(alignment: .leading, spacing: PWSpace.l) {
                TopBar(child: child, xp: model.stats(for: child).xp, onLooks: { showLooks = true },
                       onTrophies: { showTrophies = true }, onParents: onParents, onSwitch: { dismiss() })
                greeting(child)
                rewardPills(child)
                levelCard(child)
                PWTabs(tabs: [
                    .init(id: Shelf.read, title: "Read ✓", subtitle: "\(read.count) stories"),
                    .init(id: Shelf.mine, title: "Level \(child.level)", subtitle: "Your stories", dot: !made.isEmpty),
                    .init(id: Shelf.earlier, title: "Warm-ups", subtitle: child.level > 1 ? "Levels 1–\(child.level - 1)" : "None yet"),
                    .init(id: Shelf.practice, title: "Practice", subtitle: toPractise == 1 ? "1 word" : "\(toPractise) words", dot: toPractise > 0)
                ], selection: $shelfTab)
                switch shelfTab {
                case .mine:
                    if !made.isEmpty {
                        PWSectionHeader(title: "Made for \(child.firstName)", badge: "Just for you")
                        rows(made, child: child)
                    }
                    let lv = Level.number(child.level)
                    PWSectionHeader(title: "\(lv.title)", badge: "For you",
                                    trailing: "\(mine.filter { model.isRead(storyID: $0.id, childID: child.id) }.count) of \(mine.count) read")
                    rows(mine, child: child)
                    nextLevelRow(child)
                case .earlier:
                    ForEach(Array(Set(earlier.map(\.level))).sorted(by: >), id: \.self) { level in
                        PWSectionHeader(title: Level.number(level).title, trailing: "\(earlier.filter { $0.level == level }.count) stories")
                        rows(earlier.filter { $0.level == level }, child: child)
                    }
                    if earlier.isEmpty { emptyNote("Warm-up stories from earlier levels appear here as you level up.") }
                case .practice:
                    PracticeTab(childID: child.id) { practice = PracticeRequest(words: $0) }
                case .read:
                    if read.isEmpty {
                        emptyNote("Stories you finish land here, with your stars.")
                    } else {
                        PWSectionHeader(title: "Stories you’ve read", trailing: "Read them again any time")
                        rows(read, child: child)
                    }
                }
            }
            .padding(.horizontal, sizeClass == .regular ? PWSpace.xxl : PWSpace.l)
            .padding(.bottom, PWSpace.xxl)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .background(PWBackground())
        .toolbar(.hidden, for: .navigationBar)
    }

    private func greeting(_ child: ChildProfile) -> some View {
        let lv = Level.number(child.level)
        return VStack(alignment: .leading, spacing: 4) {
            Text("Hi \(child.firstName)!").font(PWFont.hero)
            Text("Level \(lv.number) · \(lv.name) is your level \(lv.emoji)").font(PWFont.callout).foregroundStyle(PWTheme.named(child.theme).inkSoft)
        }
        .foregroundStyle(PWTheme.named(child.theme).ink)
        .padding(.top, PWSpace.s)
    }

    @ViewBuilder
    private func rewardPills(_ child: ChildProfile) -> some View {
        let balance = model.balance(for: child.id)
        let stats = model.stats(for: child)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: PWSpace.s) {
                if child.rewards.screenTimeEnabled {
                    PWPill(icon: "iphone", text: RewardEngine.formatMinutes(balance.minutes), detail: "screen time", style: .primaryOutline)
                }
                if child.rewards.moneyEnabled {
                    PWPill(icon: "dollarsign.circle.fill", text: RewardEngine.formatMoney(cents: balance.cents, currencyCode: child.rewards.currencyCode),
                           detail: "saved", style: .accentOutline)
                }
                PWPill(icon: "star.fill", text: "\(stats.totalStars)", detail: "stars to spend")
                if model.wallet(for: child.id).bankedSkips > 0 {
                    PWPill(icon: "forward.fill", text: "\(model.wallet(for: child.id).bankedSkips)", detail: "saved skips")
                }
                PWPill(icon: "flame.fill", text: "\(stats.currentStreak)", detail: stats.currentStreak == 1 ? "day" : "days")
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private func levelCard(_ child: ChildProfile) -> some View {
        let pw = PWTheme.named(child.theme)
        if child.level < Level.count && !child.levelLocked {
            let progress = model.levelProgress(for: child)
            let next = Level.number(child.level + 1)
            PWCard(padding: 14) {
                HStack(spacing: PWSpace.m) {
                    Text(next.emoji).font(.system(size: 28))
                        .frame(width: 48, height: 48)
                        .background(pw.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Next: \(next.title)").font(PWFont.subhead).foregroundStyle(pw.ink)
                            Spacer()
                            Text("\(progress.stories)/\(progress.storiesNeeded) · \(progress.stars)/\(progress.starsNeeded) ⭐").font(PWFont.caption).foregroundStyle(pw.inkSoft)
                        }
                        PWProgressBar(value: progress.fraction)
                        Text(levelHint(progress))
                            .font(PWFont.caption).foregroundStyle(pw.inkSoft)
                    }
                }
            }
        }
    }

    private func levelHint(_ p: LevelProgress) -> String {
        let stories = max(p.storiesNeeded - p.stories, 0)
        let stars = max(p.starsNeeded - p.stars, 0)
        switch (stories, stars) {
        case (0, 0): return "Ready to level up!"
        case (_, 0): return "Finish \(stories) more with 2+ stars to level up"
        case (0, _): return "Earn \(stars) more ⭐ at this level to level up"
        default: return "Finish \(stories) more with 2+ stars and earn \(stars) more ⭐ to level up"
        }
    }

    @ViewBuilder
    private func rows(_ stories: [Story], child: ChildProfile) -> some View {
        let columns = sizeClass == .regular ? [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)] : [GridItem(.flexible())]
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(stories) { story in
                Button { reading = story } label: {
                    StoryRow(story: story, child: child, stars: model.bestStars(storyID: story.id, childID: child.id))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func nextLevelRow(_ child: ChildProfile) -> some View {
        let pw = PWTheme.named(child.theme)
        return Group {
            if child.level < Level.count {
                HStack(spacing: PWSpace.m) {
                    Image(systemName: "lock.fill").foregroundStyle(pw.inkSoft)
                    Text("\(Level.number(child.level + 1).title) stories unlock when you level up")
                        .font(PWFont.subhead).foregroundStyle(pw.inkSoft)
                }
                .padding(PWSpace.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous)
                    .strokeBorder(pw.border, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
            }
        }
    }

    private func emptyNote(_ text: String) -> some View {
        PWCard { Text(text).font(PWFont.callout).foregroundStyle(.secondary) }
    }
}

/// The child home top bar: logo, avatar + name, XP, trophies, parents.
struct TopBar: View {
    @Environment(\.pw) private var pw
    let child: ChildProfile
    let xp: Int
    let onLooks: () -> Void
    let onTrophies: () -> Void
    let onParents: () -> Void
    let onSwitch: () -> Void

    var body: some View {
        HStack(spacing: PWSpace.s) {
            Button(action: onSwitch) { PWLogoMark(size: 38) }
                .accessibilityLabel("Switch reader")
            Spacer(minLength: 4)
            Button(action: onLooks) {
                HStack(spacing: 8) {
                    AvatarBadge(child: child, size: 30)
                    Text(child.firstName).font(PWFont.ui(15, .semibold, relativeTo: .subheadline)).foregroundStyle(pw.ink).lineLimit(1)
                }
                .padding(.leading, 4).padding(.trailing, 12).padding(.vertical, 4)
                .background(pw.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(pw.border))
            }
            .accessibilityLabel("Change my look")
            HStack(spacing: 4) {
                Image(systemName: "sparkles").foregroundStyle(pw.accent)
                Text("\(xp) XP").font(PWFont.ui(14, .semibold, relativeTo: .subheadline)).foregroundStyle(pw.ink)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(pw.accentSoft, in: Capsule())
            .accessibilityElement(children: .combine)
            circle("trophy.fill", "Trophies", onTrophies)
            circle("lock.fill", "Parents", onParents)
        }
        .padding(.top, PWSpace.s)
    }

    private func circle(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(pw.ink)
                .frame(width: 40, height: 40)
                .background(pw.surface, in: Circle())
                .overlay(Circle().strokeBorder(pw.border))
        }
        .accessibilityLabel(label)
    }
}

struct PWProgressBar: View {
    @Environment(\.pw) private var pw
    let value: Double
    var height: CGFloat = 8
    var color: Color?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(pw.tint)
                Capsule().fill(color ?? pw.primary).frame(width: max(height, geo.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityValue("\(Int(value * 100)) percent")
    }
}

/// A library row: cover thumbnail, title, words, reward chips and stars.
struct StoryRow: View {
    @Environment(\.pw) private var pw
    let story: Story
    let child: ChildProfile
    let stars: Int?

    var body: some View {
        HStack(spacing: 14) {
            CoverArt(story: story, height: 68, width: 68, corner: 16)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(story.title).font(PWFont.headline).foregroundStyle(pw.ink).lineLimit(2).multilineTextAlignment(.leading)
                }
                Text("\(story.genre.label) · \(story.wordCount) words").font(PWFont.caption).foregroundStyle(pw.inkSoft)
                HStack(spacing: 6) {
                    if stars == nil {
                        if child.rewards.screenTimeEnabled { PWChip(text: "+\(child.rewards.minutes(forLevel: story.level)) min") }
                        if child.rewards.moneyEnabled {
                            PWChip(text: "+" + RewardEngine.formatMoney(cents: child.rewards.cents(forLevel: story.level), currencyCode: child.rewards.currencyCode))
                        }
                    } else if let stars {
                        StarsView(count: stars, size: 13)
                    }
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 8) {
                if stars == nil { PWBadge(text: story.isGenerated ? "New · for you" : "New") } else { PWBadge(text: "Read", kind: .done) }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(pw.inkSoft)
            }
        }
        .padding(12)
        .background(pw.surface, in: RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous).strokeBorder(pw.border))
        .shadow(color: .black.opacity(pw.isDark ? 0 : 0.04), radius: 5, y: 2)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the story")
    }
}

struct TrophiesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pw) private var pw
    let childID: UUID

    var body: some View {
        NavigationStack {
            if let child = model.child(childID) {
                let stats = model.stats(for: child)
                let have = model.trophies(for: child)
                let earned = Trophy.all.filter { have.contains($0.id) }
                ScrollView {
                    VStack(alignment: .leading, spacing: PWSpace.l) {
                        PWCard {
                            VStack(alignment: .leading, spacing: PWSpace.m) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        PWEyebrow(text: "Trophy shelf")
                                        Text("\(earned.count) of \(Trophy.all.count) earned").font(PWFont.title2).foregroundStyle(pw.ink)
                                    }
                                    Spacer()
                                    Text("🏆").font(.system(size: 40))
                                }
                                PWProgressBar(value: Double(earned.count) / Double(Trophy.all.count), height: 10, color: pw.accent)
                                HStack(spacing: PWSpace.s) {
                                    PWStatTile(value: "\(stats.totalStars)", label: "stars")
                                    PWStatTile(value: "\(stats.xp)", label: "XP")
                                    PWStatTile(value: "\(stats.bestStreak)", label: "best streak")
                                    PWStatTile(value: "\(stats.wordsRead)", label: "words")
                                }
                            }
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 12)], spacing: 12) {
                            ForEach(Trophy.all) { trophy in
                                TrophyCard(trophy: trophy, earned: have.contains(trophy.id))
                            }
                        }
                    }
                    .padding()
                    .frame(maxWidth: 900)
                    .frame(maxWidth: .infinity)
                }
                .background(PWBackground())
                .navigationTitle("Trophies")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.font(PWFont.headline) } }
            }
        }
    }
}

struct TrophyCard: View {
    @Environment(\.pw) private var pw
    let trophy: Trophy
    let earned: Bool

    var body: some View {
        VStack(spacing: 8) {
            Text(trophy.emoji).font(.system(size: 38))
                .grayscale(earned ? 0 : 1).opacity(earned ? 1 : 0.35)
                .frame(width: 68, height: 68)
                .background(earned ? pw.accentSoft : pw.tint.opacity(0.6), in: Circle())
                .overlay(Circle().strokeBorder(earned ? pw.accent : pw.border, lineWidth: earned ? 2 : 1))
            Text(trophy.name).font(PWFont.subhead).foregroundStyle(pw.ink).multilineTextAlignment(.center)
            Text(trophy.detail).font(PWFont.caption).foregroundStyle(pw.inkSoft).multilineTextAlignment(.center).lineLimit(3)
            if earned { PWBadge(text: "Earned", kind: .done) } else { PWBadge(text: "Locked", kind: .forYou) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 196, alignment: .top)
        .background(pw.surface, in: RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous).strokeBorder(pw.border))
        .accessibilityElement(children: .combine)
    }
}

/// Avatar buddies, rings and backgrounds, all unlocked with XP.
struct AvatarPickerView: View {
    enum Part: Hashable { case buddy, ring, backdrop }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pw) private var pw
    let childID: UUID
    @State private var part: Part = .buddy

    var body: some View {
        NavigationStack {
            if let child = model.child(childID) {
                let xp = model.stats(for: child).xp
                ScrollView {
                    VStack(spacing: PWSpace.l) {
                        PWCard {
                            HStack(spacing: PWSpace.l) {
                                AvatarBadge(child: child, size: 104)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(child.firstName).font(PWFont.title).foregroundStyle(pw.ink)
                                    HStack(spacing: 4) {
                                        Image(systemName: "sparkles").foregroundStyle(pw.accent)
                                        Text("\(xp) XP").font(PWFont.subhead).foregroundStyle(pw.ink)
                                    }
                                    Text("Read more stories to unlock new buddies, rings and backgrounds!")
                                        .font(PWFont.caption).foregroundStyle(pw.inkSoft)
                                }
                            }
                        }
                        PWTabs(tabs: [
                            .init(id: Part.buddy, title: "Buddies", subtitle: "\(Avatar.unlocked(xp: xp).count)/\(Avatar.all.count)"),
                            .init(id: Part.ring, title: "Rings", subtitle: "\(Ring.unlocked(xp: xp).count)/\(Ring.all.count)"),
                            .init(id: Part.backdrop, title: "Backgrounds", subtitle: "\(Backdrop.unlocked(xp: xp).count)/\(Backdrop.all.count)")
                        ], selection: $part)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 12) {
                            switch part {
                            case .buddy:
                                ForEach(Avatar.all) { a in
                                    tile(selected: child.avatar == a.emoji, need: a.xpNeeded, xp: xp, name: a.name) {
                                        AvatarBadge(emoji: a.emoji, ring: Ring.named(child.ring), backdrop: Backdrop.named(child.backdrop), size: 60)
                                    } action: { model.setAvatar(a.emoji, for: childID) }
                                }
                            case .ring:
                                ForEach(Ring.all) { r in
                                    tile(selected: child.ring == r.id, need: r.xpNeeded, xp: xp, name: r.name) {
                                        AvatarBadge(emoji: child.avatar, ring: r, backdrop: Backdrop.named(child.backdrop), size: 60)
                                    } action: { model.setRing(r.id, for: childID) }
                                }
                            case .backdrop:
                                ForEach(Backdrop.all) { b in
                                    tile(selected: child.backdrop == b.id, need: b.xpNeeded, xp: xp, name: b.name) {
                                        AvatarBadge(emoji: child.avatar, ring: Ring.named(child.ring), backdrop: b, size: 60)
                                    } action: { model.setBackdrop(b.id, for: childID) }
                                }
                            }
                        }
                    }
                    .padding()
                    .frame(maxWidth: 800)
                    .frame(maxWidth: .infinity)
                }
                .background(PWBackground())
                .navigationTitle("My look")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.font(PWFont.headline) } }
            }
        }
    }

    private func tile<Preview: View>(selected: Bool, need: Int, xp: Int, name: String,
                                     @ViewBuilder preview: () -> Preview, action: @escaping () -> Void) -> some View {
        let unlocked = need <= xp
        return Button(action: action) {
            VStack(spacing: 6) {
                preview()
                    .grayscale(unlocked ? 0 : 1)
                    .opacity(unlocked ? 1 : 0.35)
                    .overlay { if !unlocked { Image(systemName: "lock.fill").foregroundStyle(pw.inkSoft) } }
                Text(unlocked ? name : "\(need) XP").font(PWFont.caption).foregroundStyle(unlocked ? pw.ink : pw.inkSoft)
            }
            .frame(maxWidth: .infinity, minHeight: 104)
            .background(pw.surface, in: RoundedRectangle(cornerRadius: PWRadius.tile + 2, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: PWRadius.tile + 2, style: .continuous)
                .strokeBorder(selected ? pw.primary : pw.border, lineWidth: selected ? 2.5 : 1))
        }
        .buttonStyle(.plain)
        .disabled(!unlocked)
        .accessibilityLabel(unlocked ? name : "\(name), locked, needs \(need) XP")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
