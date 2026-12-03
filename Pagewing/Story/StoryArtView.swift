import SwiftUI
import UIKit
import PagewingCore

/// Loads bundled story pictures, decoded once and kept in a small memory cache.
enum StoryArtImages {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 40
        return c
    }()

    static func image(storyID: String, pageIndex: Int) -> UIImage? {
        guard let url = StoryArt.imageURL(storyID: storyID, pageIndex: pageIndex) else { return nil }
        let key = url.path as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let img = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(img, forKey: key)
        return img
    }

    static func hasArt(storyID: String) -> Bool { StoryArt.coverURL(storyID: storyID) != nil }
}

/// One page's illustration with gentle, on-device motion:
/// a slow Ken Burns drift toward the page's focal point, a light parallax drift of the effect layer,
/// and a small looping effect (water shimmer, clouds, leaves, snow…). With Reduce Motion it is a still picture.
/// Changing `pageIndex` crossfades to the next picture.
struct StoryArtView: View {
    let storyID: String
    let pageIndex: Int
    var corner: CGFloat = 18
    /// Tests and screenshots can force the still path.
    var forceReduceMotion = false

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    var reduceMotion: Bool { forceReduceMotion || systemReduceMotion }

    var body: some View {
        ZStack {
            StoryArtPage(storyID: storyID, pageIndex: pageIndex, reduceMotion: reduceMotion)
                .id(pageIndex)
                .transition(.opacity)
        }
        .animation(.easeInOut(duration: reduceMotion ? 0.2 : 0.6), value: pageIndex)
        .aspectRatio(4.0 / 3.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// A single picture plus its motion. Split out so each page gets its own start time.
struct StoryArtPage: View {
    let storyID: String
    let pageIndex: Int
    let reduceMotion: Bool
    @State private var start = Date()

    var body: some View {
        let art = StoryArt.art(storyID: storyID, pageIndex: pageIndex)
        GeometryReader { geo in
            if let img = StoryArtImages.image(storyID: storyID, pageIndex: pageIndex) {
                if reduceMotion {
                    picture(img, size: geo.size, camera: .identity)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                        let t = ctx.date.timeIntervalSince(start)
                        let cam = KenBurns.camera(for: art, at: t, reduceMotion: false)
                        ZStack {
                            picture(img, size: geo.size, camera: cam)
                            StoryEffectLayer(effect: art.effect, time: t)
                                // Parallax: the effect layer drifts a little further than the picture.
                                .offset(x: cam.offsetX * geo.size.width * 1.5, y: cam.offsetY * geo.size.height * 1.5)
                                .opacity(cam.effectOpacity)
                                .allowsHitTesting(false)
                        }
                    }
                }
            } else {
                Color.clear
            }
        }
    }

    private func picture(_ img: UIImage, size: CGSize, camera: ArtCamera) -> some View {
        Image(uiImage: img)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fill)
            .frame(width: size.width, height: size.height)
            .scaleEffect(camera.scale)
            .offset(x: camera.offsetX * size.width, y: camera.offsetY * size.height)
            .frame(width: size.width, height: size.height)
            .clipped()
    }
}

/// Small looping particle effects drawn with Canvas; deterministic (seeded by index) so nothing flickers.
struct StoryEffectLayer: View {
    let effect: PageArt.Effect
    let time: Double

    var body: some View {
        Canvas { ctx, size in
            draw(&ctx, size)
        }
    }

    private func r(_ i: Int, _ salt: Double) -> Double {
        let x = sin(Double(i) * 12.9898 + salt * 78.233) * 43758.5453
        return x - floor(x)
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height, t = time
        switch effect {
        case .none:
            return
        case .sparkle, .fireflies, .stars:
            let n = effect == .stars ? 18 : 14
            let colour: Color = effect == .fireflies ? Color(red: 1, green: 0.93, blue: 0.55) : .white
            for i in 0..<n {
                let tw = 0.5 + 0.5 * sin(t * (0.8 + r(i, 1)) + r(i, 2) * 6.28)
                let driftX = effect == .fireflies ? sin(t * 0.3 + Double(i)) * 10 : 0
                let driftY = effect == .fireflies ? cos(t * 0.25 + Double(i)) * 8 : 0
                let x = r(i, 3) * w + driftX
                let y = (effect == .stars ? r(i, 4) * 0.5 : r(i, 4)) * h + driftY
                let s = (effect == .fireflies ? 5 : 3.5) * (0.6 + tw * 0.6)
                ctx.opacity = 0.15 + tw * 0.6
                ctx.fill(Path(ellipseIn: CGRect(x: x - s, y: y - s, width: s * 2, height: s * 2)), with: .color(colour))
                ctx.opacity = 0.12 * tw
                ctx.fill(Path(ellipseIn: CGRect(x: x - s * 3, y: y - s * 3, width: s * 6, height: s * 6)), with: .color(colour))
            }
        case .clouds, .fog:
            for i in 0..<(effect == .fog ? 4 : 3) {
                let speed = 4 + r(i, 1) * 5
                let cw = w * (0.45 + r(i, 2) * 0.3)
                let x = (r(i, 3) * (w + cw) + t * speed).truncatingRemainder(dividingBy: w + cw) - cw
                let y = (effect == .fog ? 0.45 + r(i, 4) * 0.4 : 0.04 + r(i, 4) * 0.25) * h
                ctx.opacity = effect == .fog ? 0.16 : 0.14
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: cw, height: cw * 0.28)), with: .color(.white))
            }
        case .water:
            for i in 0..<16 {
                let y = (0.55 + r(i, 1) * 0.42) * h
                let x = r(i, 2) * w + sin(t * 0.6 + Double(i)) * 12
                let a = max(0, sin(t * (0.9 + r(i, 3)) + r(i, 4) * 6.28))
                ctx.opacity = 0.35 * a
                var p = Path()
                p.move(to: CGPoint(x: x - 14, y: y))
                p.addQuadCurve(to: CGPoint(x: x + 14, y: y), control: CGPoint(x: x, y: y - 3))
                ctx.stroke(p, with: .color(.white), lineWidth: 1.6)
            }
        case .leaves, .snow, .rain, .bubbles, .steam:
            let n = effect == .rain ? 28 : 12
            for i in 0..<n {
                let speed: Double
                switch effect {
                case .rain: speed = 0.9 + r(i, 1) * 0.4
                case .bubbles, .steam: speed = -(0.05 + r(i, 1) * 0.05)
                default: speed = 0.05 + r(i, 1) * 0.05
                }
                var phase = (r(i, 2) + t * speed).truncatingRemainder(dividingBy: 1)
                if phase < 0 { phase += 1 }
                let sway = sin(t * 0.8 + Double(i) * 1.7) * (effect == .rain ? 0 : 14)
                var x = r(i, 3) * w + sway
                if effect == .steam { x = (0.35 + r(i, 3) * 0.3) * w + sway }
                let y = (effect == .steam ? 0.2 + phase * 0.5 : phase) * h
                let fade = min(phase / 0.1, (1 - phase) / 0.1, 1)
                switch effect {
                case .rain:
                    ctx.opacity = 0.25 * fade
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x - 3, y: y + 14))
                    ctx.stroke(p, with: .color(.white), lineWidth: 1.2)
                case .snow:
                    ctx.opacity = 0.75 * fade
                    let s = 2.5 + r(i, 4) * 2.5
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: s, height: s)), with: .color(.white))
                case .bubbles:
                    ctx.opacity = 0.5 * fade
                    let s = 4 + r(i, 4) * 7
                    ctx.stroke(Path(ellipseIn: CGRect(x: x, y: y, width: s, height: s)), with: .color(.white), lineWidth: 1.2)
                case .steam:
                    ctx.opacity = 0.12 * fade
                    let s = 18 + (1 - phase) * 24
                    ctx.fill(Path(ellipseIn: CGRect(x: x - s / 2, y: y, width: s, height: s)), with: .color(.white))
                default: // leaves
                    ctx.opacity = 0.85 * fade
                    var leaf = ctx
                    leaf.translateBy(x: x, y: y)
                    leaf.rotate(by: .radians(sin(t + Double(i)) * 0.9))
                    let colours: [Color] = [Color(red: 0.93, green: 0.6, blue: 0.25), Color(red: 0.85, green: 0.42, blue: 0.3), Color(red: 0.6, green: 0.7, blue: 0.4)]
                    leaf.fill(Path(ellipseIn: CGRect(x: -6, y: -3, width: 12, height: 6)), with: .color(colours[i % 3]))
                }
            }
        }
    }
}
