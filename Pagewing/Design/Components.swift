import SwiftUI
import PagewingCore

// MARK: - Surfaces

/// White rounded card with a hairline border: the basic building block.
struct PWCard<Content: View>: View {
    @Environment(\.pw) private var pw
    var padding: CGFloat = PWSpace.l
    var fill: Color?
    var stroke: Color?
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill ?? pw.surface, in: RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: PWRadius.card, style: .continuous).strokeBorder(stroke ?? pw.border, lineWidth: 1))
            .shadow(color: .black.opacity(pw.isDark ? 0 : 0.05), radius: 6, y: 2)
    }
}

/// Screen background colour for the active theme.
struct PWBackground: View {
    @Environment(\.pw) private var pw
    var body: some View { pw.background.ignoresSafeArea() }
}

// MARK: - Pills, chips, badges

struct PWPill: View {
    enum Style { case plain, primaryOutline, accentOutline }
    @Environment(\.pw) private var pw
    var icon: String?
    var emoji: String?
    let text: String
    var detail: String?
    var style: Style = .plain
    var chevron = false

    var body: some View {
        HStack(spacing: 6) {
            if let emoji { Text(emoji).font(PWFont.subhead) }
            if let icon { Image(systemName: icon).font(PWFont.subhead).foregroundStyle(iconColor) }
            Text(text).font(PWFont.ui(16, .semibold, relativeTo: .callout)).foregroundStyle(pw.ink)
            if let detail { Text(detail).font(PWFont.caption).foregroundStyle(pw.inkSoft) }
            if chevron { Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(strokeColor) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(pw.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(strokeColor, lineWidth: style == .plain ? 1 : 1.5))
    }

    private var strokeColor: Color {
        switch style {
        case .plain: pw.border
        case .primaryOutline: pw.primary
        case .accentOutline: pw.accent
        }
    }

    private var iconColor: Color {
        switch style {
        case .plain: pw.accent
        case .primaryOutline: pw.primary
        case .accentOutline: pw.accentInk
        }
    }
}

/// Small tinted chip, e.g. "+4 min" on a story row.
struct PWChip: View {
    @Environment(\.pw) private var pw
    let text: String
    var body: some View {
        Text(text)
            .font(PWFont.caption)
            .foregroundStyle(pw.tintInk)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(pw.tint, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

struct PWBadge: View {
    enum Kind { case new, forYou, done }
    @Environment(\.pw) private var pw
    let text: String
    var kind: Kind = .new

    var body: some View {
        Text(text.uppercased())
            .font(PWFont.ui(11, .bold, relativeTo: .caption2))
            .tracking(0.8)
            .foregroundStyle(fg)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(bg, in: Capsule())
    }

    private var fg: Color {
        switch kind {
        case .new: pw.accentInk
        case .forYou: pw.tintInk
        case .done: pw.success
        }
    }

    private var bg: Color {
        switch kind {
        case .new: pw.accentSoft
        case .forYou: pw.tint
        case .done: pw.success.opacity(0.14)
        }
    }
}

/// Uppercase spaced label, e.g. "QUESTION 1 OF 3".
struct PWEyebrow: View {
    @Environment(\.pw) private var pw
    let text: String
    var color: Color?
    var body: some View {
        Text(text.uppercased())
            .font(PWFont.label)
            .tracking(1.1)
            .foregroundStyle(color ?? pw.inkSoft)
    }
}

// MARK: - Buttons

struct PWButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, accent }
    @Environment(\.pw) private var pw
    @Environment(\.isEnabled) private var enabled
    var kind: Kind = .primary
    var expand = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PWFont.headline)
            .foregroundStyle(fg)
            .padding(.vertical, 14)
            .padding(.horizontal, 22)
            .frame(maxWidth: expand ? .infinity : nil, minHeight: 52)
            .background(bg, in: Capsule())
            .overlay(Capsule().strokeBorder(kind == .secondary ? pw.border : .clear, lineWidth: 1.5))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }

    private var fg: Color {
        switch kind {
        case .primary: pw.onPrimary
        case .secondary: pw.ink
        case .accent: Color(hex: "#3B2500")
        }
    }

    private var bg: Color {
        switch kind {
        case .primary: pw.primary
        case .secondary: pw.surface
        case .accent: pw.accent
        }
    }
}

/// One segment of the reader's bottom control bar.
struct PWBarButton: View {
    @Environment(\.pw) private var pw
    let icon: String
    let title: String
    var prominent = false
    var dot = false
    var badge: String?
    var dimmed = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon).font(.system(size: 18, weight: .bold))
                    if dot {
                        Circle().fill(Color(hex: "#E5484D")).frame(width: 8, height: 8).offset(x: 9, y: -3)
                    }
                    if let badge {
                        Text(badge)
                            .font(PWFont.ui(11, .bold, relativeTo: .caption2))
                            .foregroundStyle(dimmed ? pw.inkSoft : pw.skipFill)
                            .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                            .background(dimmed ? pw.border : pw.skipInk, in: Capsule())
                            .offset(x: 16, y: -8)
                    }
                }
                Text(title).font(PWFont.ui(14, .semibold, relativeTo: .footnote))
            }
            .foregroundStyle(prominent ? pw.onPrimary : pw.ink)
            .opacity(dimmed ? 0.5 : 1)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(prominent ? pw.primary : pw.surface, in: RoundedRectangle(cornerRadius: PWRadius.tile, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: PWRadius.tile, style: .continuous).strokeBorder(prominent ? .clear : pw.border))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Tiles and tabs

struct PWStatTile: View {
    @Environment(\.pw) private var pw
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(PWFont.ui(20, .bold, relativeTo: .title3)).foregroundStyle(pw.ink)
            Text(label).font(PWFont.caption).foregroundStyle(pw.inkSoft)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(pw.tint.opacity(pw.isDark ? 1 : 0.55), in: RoundedRectangle(cornerRadius: PWRadius.tile, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: PWRadius.tile, style: .continuous).strokeBorder(pw.border))
        .accessibilityElement(children: .combine)
    }
}

/// Segmented tabs in a tinted tray, the selected one lifted onto a white card.
struct PWTabs<ID: Hashable>: View {
    struct Tab: Identifiable {
        let id: ID
        let title: String
        let subtitle: String
        var dot = false
    }

    @Environment(\.pw) private var pw
    let tabs: [Tab]
    @Binding var selection: ID

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tabs) { tab in
                let on = tab.id == selection
                Button { withAnimation(.snappy) { selection = tab.id } } label: {
                    VStack(spacing: 1) {
                        Text(tab.title).font(PWFont.ui(15, on ? .semibold : .medium, relativeTo: .subheadline))
                        Text(tab.subtitle).font(PWFont.caption)
                    }
                    .foregroundStyle(on ? pw.primary : pw.inkSoft)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(on ? pw.surface : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        if tab.dot { Circle().fill(pw.accent).frame(width: 7, height: 7).padding(8) }
                    }
                    .shadow(color: .black.opacity(on && !pw.isDark ? 0.06 : 0), radius: 3, y: 1)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(pw.tint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(pw.border))
    }
}

// MARK: - Avatar, logo, stars, covers

/// The child's avatar: emoji on their backdrop, inside their ring.
struct AvatarBadge: View {
    let emoji: String
    var ring: Ring = Ring.all[0]
    var backdrop: Backdrop = Backdrop.all[0]
    var size: CGFloat = 40

    init(child: ChildProfile, size: CGFloat = 40) {
        emoji = child.avatar
        ring = Ring.named(child.ring)
        backdrop = Backdrop.named(child.backdrop)
        self.size = size
    }

    init(emoji: String, ring: Ring = Ring.all[0], backdrop: Backdrop = Backdrop.all[0], size: CGFloat = 40) {
        self.emoji = emoji
        self.ring = ring
        self.backdrop = backdrop
        self.size = size
    }

    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: backdrop.colors.map(Color.init(hex:)), startPoint: .topLeading, endPoint: .bottomTrailing))
            Text(emoji).font(.system(size: size * 0.56))
        }
        .frame(width: size, height: size)
        .overlay(
            Circle().strokeBorder(
                AngularGradient(colors: (ring.colors + [ring.colors[0]]).map(Color.init(hex:)), center: .center),
                lineWidth: max(2, size * 0.07))
        )
        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
        .accessibilityHidden(true)
    }
}

/// Pagewing's app mark (original artwork in Assets.xcassets/LogoMark).
struct PWLogoMark: View {
    var size: CGFloat = 36
    var body: some View {
        Image("LogoMark")
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            .accessibilityLabel("Pagewing")
    }
}

struct StarsView: View {
    @Environment(\.pw) private var pw
    let count: Int
    var size: CGFloat = 14

    var body: some View {
        HStack(spacing: size * 0.18) {
            ForEach(0..<3, id: \.self) { i in
                Image(systemName: "star.fill")
                    .font(.system(size: size, weight: .bold))
                    .foregroundStyle(i < count ? pw.accent : pw.border)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(count) of 3 stars")
    }
}

/// Library cover: the story's first-page illustration when it has one (docs/illustrations.md),
/// otherwise the story's colour and emoji on a soft painted gradient (personalised stories).
struct CoverArt: View {
    let story: Story
    var height: CGFloat = 120
    var width: CGFloat?
    var corner: CGFloat = 14

    var body: some View {
        if let img = StoryArtImages.image(storyID: story.id, pageIndex: 0) {
            Image(uiImage: img)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: width, height: height)
                .frame(maxWidth: width == nil ? .infinity : nil)
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                .accessibilityHidden(true)
        } else {
            emojiCover
        }
    }

    private var emojiCover: some View {
        let base = Color(hex: story.color)
        return ZStack {
            LinearGradient(colors: [base.opacity(0.35), base.opacity(0.75)], startPoint: .top, endPoint: .bottom)
            Ellipse().fill(.white.opacity(0.35)).frame(width: (width ?? height) * 0.9, height: height * 0.35).offset(y: height * 0.38)
            Circle().fill(.white.opacity(0.45)).frame(width: height * 0.32).offset(x: -(width ?? height) * 0.28, y: -height * 0.28)
            Text(story.emoji).font(.system(size: height * 0.48)).shadow(color: .black.opacity(0.12), radius: 2, y: 2)
        }
        .frame(width: width, height: height)
        .frame(maxWidth: width == nil ? .infinity : nil)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Section title row: "Level 3 · Fledgling  [FOR YOU]        4 of 6 read".
struct PWSectionHeader: View {
    @Environment(\.pw) private var pw
    let title: String
    var badge: String?
    var trailing: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(PWFont.headline).foregroundStyle(pw.ink)
            if let badge { PWBadge(text: badge, kind: .forYou) }
            Spacer(minLength: 4)
            if let trailing { Text(trailing).font(PWFont.caption).foregroundStyle(pw.inkSoft) }
        }
    }
}

/// Simple wrapping layout used for word-by-word reading text.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, maxX: CGFloat = 0
        for sub in subviews {
            let s = sub.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width {
                y += lineHeight + lineSpacing
                x = 0
                lineHeight = 0
            }
            x += s.width + spacing
            maxX = max(maxX, x - spacing)
            lineHeight = max(lineHeight, s.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineHeight: CGFloat = 0
        for sub in subviews {
            let s = sub.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX {
                y += lineHeight + lineSpacing
                x = bounds.minX
                lineHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            lineHeight = max(lineHeight, s.height)
        }
    }
}

struct Shake: GeometryEffect {
    var amount: CGFloat
    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 8 * sin(amount * .pi * 4), y: 0))
    }
}

/// Six colour swatches for picking a reader theme.
struct ThemePicker: View {
    @Binding var selection: ThemeID

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 10)], spacing: 10) {
            ForEach(ThemeID.allCases, id: \.self) { id in
                let t = PWTheme.named(id)
                Button { selection = id } label: {
                    VStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Circle().fill(t.primary).frame(width: 18, height: 18)
                            Circle().fill(t.accent).frame(width: 18, height: 18)
                            Circle().fill(t.readFill).frame(width: 18, height: 18)
                        }
                        Text(id.label).font(PWFont.caption).foregroundStyle(t.ink)
                    }
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(t.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(selection == id ? t.primary : t.border, lineWidth: selection == id ? 2.5 : 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(id.label) theme")
                .accessibilityAddTraits(selection == id ? .isSelected : [])
            }
        }
    }
}

/// Parent-area lists and forms on the theme background with Lexend text.
private struct PWListStyle: ViewModifier {
    @Environment(\.pw) private var pw
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(pw.background.ignoresSafeArea())
            .font(PWFont.body)
            .foregroundStyle(pw.ink)
    }
}

extension View {
    func pwList() -> some View { modifier(PWListStyle()) }
}

/// A skipped word: coral tint, dashed outline and a skip icon (never colour alone).
struct SkippedChip: View {
    @Environment(\.pw) private var pw
    let text: String
    var size: CGFloat = 16

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        HStack(spacing: 5) {
            Image(systemName: "forward.fill").font(.system(size: size * 0.6, weight: .bold))
            Text(text).font(PWFont.ui(size, .semibold, relativeTo: .body))
        }
        .foregroundStyle(pw.skipInk)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(pw.skipFill, in: shape)
        .overlay(shape.strokeBorder(pw.skipInk, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
        .accessibilityLabel("\(text), skipped")
    }
}
