import CoreText
import SwiftUI
import UIKit
import PagewingCore

/// Pagewing's design tokens. Every screen reads colours from the active `PWTheme`
/// (`@Environment(\.pw)`) so the six reader themes, Night included, restyle the whole app.
struct PWTheme: Equatable {
    let id: ThemeID
    let isDark: Bool
    /// Page background behind cards.
    let background: Color
    /// Cards, sheets, reading page.
    let surface: Color
    /// Hairline borders around cards and pills.
    let border: Color
    /// Main text and soft secondary text.
    let ink: Color
    let inkSoft: Color
    /// Brand colour: filled buttons, selected tabs, progress.
    let primary: Color
    let onPrimary: Color
    /// Tinted fills for chips and stat tiles.
    let tint: Color
    let tintInk: Color
    /// Warm highlight: stars, rewards, NEW badges, the current word outline.
    let accent: Color
    let accentSoft: Color
    let accentInk: Color
    /// Words already read.
    let readFill: Color
    let readInk: Color
    /// Words the reader skipped: coral tint, dashed outline and a skip icon, so it never relies on colour alone.
    let skipFill: Color
    let skipInk: Color
    let success: Color
    let danger: Color

    static func named(_ id: ThemeID) -> PWTheme {
        switch id {
        case .lagoon: .lagoon
        case .meadow: .meadow
        case .sunset: .sunset
        case .berry: .berry
        case .sky: .sky
        case .night: .night
        }
    }

    private static func light(_ id: ThemeID, primary: String, deepInk: String, bg: String, border: String, tint: String,
                              readFill: String = "#DCF2E5", readInk: String = "#1E7552") -> PWTheme {
        PWTheme(id: id, isDark: false, background: Color(hex: bg), surface: .white, border: Color(hex: border),
                ink: Color(hex: deepInk), inkSoft: Color(hex: deepInk).opacity(0.68),
                primary: Color(hex: primary), onPrimary: .white, tint: Color(hex: tint), tintInk: Color(hex: primary),
                accent: Color(hex: "#F2B33D"), accentSoft: Color(hex: "#FFF4DA"), accentInk: Color(hex: "#875500"),
                readFill: Color(hex: readFill), readInk: Color(hex: readInk),
                skipFill: Color(hex: "#FDE3DC"), skipInk: Color(hex: "#9E3418"),
                success: Color(hex: "#2E9E6B"), danger: Color(hex: "#C94A45"))
    }

    static let lagoon = light(.lagoon, primary: "#166A84", deepInk: "#16303B", bg: "#EDF4F8", border: "#D6E4EC", tint: "#E0F0F5")
    static let meadow = light(.meadow, primary: "#276E43", deepInk: "#1B3324", bg: "#EFF6EC", border: "#D5E6D2", tint: "#E1F1E3",
                              readFill: "#DDF0FA", readInk: "#1F5F8A")
    static let sunset = light(.sunset, primary: "#A3432A", deepInk: "#3A2219", bg: "#FCF2EC", border: "#F0DCD0", tint: "#FBE5DA")
    static let berry = light(.berry, primary: "#7447AE", deepInk: "#2B1F3D", bg: "#F4EFFA", border: "#E3D9F1", tint: "#ECE3F8")
    static let sky = light(.sky, primary: "#2563C9", deepInk: "#172A45", bg: "#EDF3FC", border: "#D6E2F4", tint: "#E0EBFA")
    /// Calm and dim for bedtime: navy page, warm off-white text, muted highlights.
    static let night = PWTheme(
        id: .night, isDark: true, background: Color(hex: "#111726"), surface: Color(hex: "#1A2233"), border: Color(hex: "#2A3449"),
        ink: Color(hex: "#ECE6D6"), inkSoft: Color(hex: "#A3ABBA"), primary: Color(hex: "#7FB3CF"), onPrimary: Color(hex: "#0E1420"),
        tint: Color(hex: "#223049"), tintInk: Color(hex: "#9CC6DD"), accent: Color(hex: "#D9A743"), accentSoft: Color(hex: "#2C2919"),
        accentInk: Color(hex: "#E8C06A"), readFill: Color(hex: "#1D3A31"), readInk: Color(hex: "#A6DBC2"),
        skipFill: Color(hex: "#3B2326"), skipInk: Color(hex: "#F4AE9F"),
        success: Color(hex: "#6CC79B"), danger: Color(hex: "#E58A84"))
}

private struct PWThemeKey: EnvironmentKey {
    static let defaultValue = PWTheme.lagoon
}

extension EnvironmentValues {
    var pw: PWTheme {
        get { self[PWThemeKey.self] }
        set { self[PWThemeKey.self] = newValue }
    }
}

extension View {
    /// Applies a reader theme to everything below, including system controls.
    func pwTheme(_ theme: PWTheme) -> some View {
        environment(\.pw, theme)
            .tint(theme.primary)
            .preferredColorScheme(theme.isDark ? .dark : .light)
    }
}

/// Spacing and corner radii.
enum PWSpace {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

enum PWRadius {
    static let chip: CGFloat = 10
    static let tile: CGFloat = 14
    static let card: CGFloat = 18
    static let sheet: CGFloat = 26
}

/// Lexend throughout the interface. Every style scales with Dynamic Type.
enum PWFont {
    enum Weight: String {
        case regular = "Lexend-Regular", medium = "Lexend-Medium", semibold = "Lexend-SemiBold", bold = "Lexend-Bold"
    }

    static func ui(_ size: CGFloat, _ weight: Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(weight.rawValue, size: size, relativeTo: style)
    }

    static let hero = ui(34, .bold, relativeTo: .largeTitle)
    static let title = ui(26, .bold, relativeTo: .title)
    static let title2 = ui(21, .semibold, relativeTo: .title2)
    static let headline = ui(17, .semibold, relativeTo: .headline)
    static let body = ui(16, .regular, relativeTo: .body)
    static let callout = ui(15, .regular, relativeTo: .callout)
    static let subhead = ui(14, .medium, relativeTo: .subheadline)
    static let caption = ui(12.5, .medium, relativeTo: .caption)
    static let label = ui(12, .semibold, relativeTo: .caption)

    /// Story text. Big for the youngest levels, book-sized for teens.
    static func readingSize(level: Int, scale: Double, wide: Bool) -> CGFloat {
        let base: Double
        switch level {
        case ...1: base = 38
        case 2...3: base = 32
        case 4...6: base = 27
        case 7...9: base = 23
        default: base = 21
        }
        return CGFloat(base * min(max(scale, 0.7), 1.6) * (wide ? 1.25 : 1))
    }

    static func reading(_ choice: FontChoice, size: CGFloat) -> Font {
        switch choice {
        case .standard: .system(size: size, weight: .medium, design: .rounded)
        case .lexend: .custom("Lexend-Regular", fixedSize: size)
        case .openDyslexic: .custom("OpenDyslexic-Regular", fixedSize: size * 0.88)
        }
    }

    /// Roomier lines help early and dyslexic readers track the text.
    static func lineGap(_ choice: FontChoice, size: CGFloat) -> CGFloat {
        choice == .openDyslexic ? size * 0.55 : size * 0.42
    }
}

/// Kept for older call sites and tests.
enum Theme {
    static func readingSize(level: Int, scale: Double, wide: Bool) -> CGFloat {
        PWFont.readingSize(level: level, scale: scale, wide: wide)
    }
}

enum HexColor {
    /// "#RRGGBB" → 0…1 components. Bad input gives a soft blue.
    static func rgb(_ hex: String) -> (r: Double, g: Double, b: Double) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return (0.36, 0.55, 0.94) }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }
}

extension Color {
    init(hex: String) {
        let c = HexColor.rgb(hex)
        self.init(red: c.r, green: c.g, blue: c.b)
    }
}

enum FontRegistry {
    /// Registers bundled fonts (Lexend and OpenDyslexic, SIL Open Font License 1.1) in case
    /// UIAppFonts didn't (already-registered fonts are skipped).
    @MainActor
    static func registerBundledFonts() {
        for ext in ["otf", "ttf"] {
            for url in Bundle.main.urls(forResourcesWithExtension: ext, subdirectory: nil) ?? [] {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
        styleNavigationBars()
    }

    /// Lexend in navigation bar titles, scaled with Dynamic Type.
    @MainActor
    private static func styleNavigationBars() {
        let metrics = UIFontMetrics(forTextStyle: .headline)
        let big = UIFontMetrics(forTextStyle: .largeTitle)
        guard let title = UIFont(name: "Lexend-SemiBold", size: 17), let large = UIFont(name: "Lexend-Bold", size: 32) else { return }
        let bar = UINavigationBar.appearance()
        bar.titleTextAttributes = [.font: metrics.scaledFont(for: title)]
        bar.largeTitleTextAttributes = [.font: big.scaledFont(for: large)]
    }
}
