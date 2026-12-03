import CoreText
import SwiftUI
import PagewingCore

enum Theme {
    static let accent = Color(hex: "#5B8DEF")
    static let sun = Color(hex: "#F6B73C")
    static let leaf = Color(hex: "#7BC47F")
    static let coral = Color(hex: "#F28C6B")
    static let highlight = Color(hex: "#FFE27A")
    static let paper = Color(hex: "#FFFBF2")

    /// Base reading size by level: big print for the youngest, book-sized for teens.
    static func readingSize(level: Int, scale: Double, wide: Bool) -> CGFloat {
        let base: Double
        switch level {
        case ...1: base = 40
        case 2...3: base = 34
        case 4...6: base = 28
        case 7...9: base = 24
        default: base = 21
        }
        return CGFloat(base * min(max(scale, 0.7), 1.6) * (wide ? 1.25 : 1))
    }

    static func readingFont(_ choice: FontChoice, size: CGFloat) -> Font {
        switch choice {
        case .standard: .system(size: size, weight: .medium, design: .rounded)
        case .lexend: .custom("Lexend", size: size)
        case .openDyslexic: .custom("OpenDyslexic-Regular", size: size * 0.9)
        }
    }

    /// Extra line spacing helps early and dyslexic readers track lines.
    static func lineSpacing(_ choice: FontChoice, size: CGFloat) -> CGFloat {
        choice == .openDyslexic ? size * 0.45 : size * 0.35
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
    /// Registers the bundled OpenDyslexic and Lexend fonts (both SIL Open Font License 1.1).
    static func registerBundledFonts() {
        for ext in ["otf", "ttf"] {
            for url in Bundle.main.urls(forResourcesWithExtension: ext, subdirectory: nil) ?? [] {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }
}

/// Placeholder cover art: the story's colour and emoji. Real illustrations replace this later.
struct CoverArt: View {
    let story: Story
    var height: CGFloat = 120
    var corner: CGFloat = 18

    var body: some View {
        let base = Color(hex: story.color)
        ZStack {
            LinearGradient(colors: [base.opacity(0.95), base.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(.white.opacity(0.18)).frame(width: height * 1.1).offset(x: height * 0.6, y: -height * 0.35)
            Circle().fill(.white.opacity(0.12)).frame(width: height * 0.7).offset(x: -height * 0.7, y: height * 0.4)
            Text(story.emoji).font(.system(size: height * 0.5))
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .accessibilityHidden(true)
    }
}

struct StarsView: View {
    let count: Int
    var size: CGFloat = 14

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                Image(systemName: i < count ? "star.fill" : "star")
                    .font(.system(size: size))
                    .foregroundStyle(i < count ? Theme.sun : Color.secondary.opacity(0.4))
            }
        }
        .accessibilityLabel("\(count) of 3 stars")
    }
}

struct BigButtonStyle: ButtonStyle {
    var color: Color = Theme.accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.title3, design: .rounded, weight: .bold))
            .foregroundStyle(.white)
            .padding(.vertical, 14)
            .padding(.horizontal, 22)
            .frame(minWidth: 120)
            .background(color.opacity(configuration.isPressed ? 0.75 : 1), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}
