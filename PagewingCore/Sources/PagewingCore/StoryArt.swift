import Foundation

/// Per-page illustration metadata, stored as an `art` array beside `pages` in the story JSON.
/// The images live in StoryArt/<story-id>/<page>.webp (page numbers start at 1).
public struct PageArt: Codable, Sendable, Hashable {
    /// Where the camera drifts toward, as fractions of the image (0...1, origin top-left).
    public var focus: [Double]
    /// Ken Burns move: in, out, left, right, up or down.
    public var pan: Pan
    /// Small looping overlay drawn on top of the picture.
    public var effect: Effect

    public enum Pan: String, Codable, Sendable, CaseIterable { case `in`, out, left, right, up, down }
    public enum Effect: String, Codable, Sendable, CaseIterable {
        case sparkle, clouds, water, leaves, stars, bubbles, snow, steam, rain, fireflies, fog, none
    }

    public init(focus: [Double], pan: Pan, effect: Effect) {
        self.focus = focus
        self.pan = pan
        self.effect = effect
    }

    public var focusX: Double { focus.first.map { min(max($0, 0), 1) } ?? 0.5 }
    public var focusY: Double { focus.count > 1 ? min(max(focus[1], 0), 1) : 0.5 }

    /// True when the numbers are usable: two coordinates inside the image.
    public var isValid: Bool { focus.count == 2 && focus.allSatisfy { (0...1).contains($0) } }

    public static let still = PageArt(focus: [0.5, 0.5], pan: .in, effect: .none)
}

/// The camera at one moment: scale >= 1 and an offset as a fraction of the view size.
public struct ArtCamera: Sendable, Equatable {
    public var scale: Double
    public var offsetX: Double
    public var offsetY: Double
    /// Opacity of the effect overlay (0 when motion is reduced).
    public var effectOpacity: Double

    public static let identity = ArtCamera(scale: 1, offsetX: 0, offsetY: 0, effectOpacity: 0)
}

/// Gentle Ken Burns maths, kept free of UI so it is unit-tested on Linux.
public enum KenBurns {
    /// Seconds for one slow drift; the move then eases back the other way (ping-pong) so it never jumps.
    public static let period: Double = 18
    /// Maximum zoom; small so the picture never feels like it is rushing.
    public static let maxZoom: Double = 1.12

    /// Camera for `art` at `time` seconds after the page appeared. With Reduce Motion the picture
    /// is still: no zoom, no pan and no effect overlay.
    public static func camera(for art: PageArt, at time: Double, reduceMotion: Bool) -> ArtCamera {
        guard !reduceMotion else { return .identity }
        let cycle = (max(time, 0) / period).truncatingRemainder(dividingBy: 2)
        let linear = cycle <= 1 ? cycle : 2 - cycle
        let p = linear * linear * (3 - 2 * linear)            // smoothstep easing
        let minZoom = 1.02, zoomRange = maxZoom - minZoom
        // Toward the focal point: shift so the focus moves toward the centre as we zoom.
        let fx = (0.5 - art.focusX), fy = (0.5 - art.focusY)
        var scale = 1.04, ox = 0.0, oy = 0.0
        switch art.pan {
        case .in:
            scale = minZoom + zoomRange * p
            ox = fx * (scale - 1); oy = fy * (scale - 1)
        case .out:
            scale = maxZoom - zoomRange * p
            ox = fx * (scale - 1); oy = fy * (scale - 1)
        case .left, .right:
            scale = 1.08
            let travel = (scale - 1) / 2 * 0.9
            ox = (art.pan == .right ? 1 : -1) * travel * (p * 2 - 1) * -1
            oy = fy * (scale - 1)
        case .up, .down:
            scale = 1.08
            let travel = (scale - 1) / 2 * 0.9
            oy = (art.pan == .down ? 1 : -1) * travel * (p * 2 - 1) * -1
            ox = fx * (scale - 1)
        }
        // Never let an edge of the picture show: the offset can't exceed the extra margin.
        let limit = (scale - 1) / 2
        ox = min(max(ox, -limit), limit)
        oy = min(max(oy, -limit), limit)
        return ArtCamera(scale: scale, offsetX: ox, offsetY: oy, effectOpacity: 1)
    }
}

/// Finds bundled illustrations and their metadata.
public enum StoryArt {
    private struct Entry: Decodable { let id: String; let art: [PageArt]? }

    /// story id -> per-page art, read once from the bundled story JSON.
    public static let metadata: [String: [PageArt]] = {
        var out: [String: [PageArt]] = [:]
        for level in 1...Level.count {
            let name = String(format: "level%02d", level)
            guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Stories")
                ?? Bundle.module.url(forResource: name, withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let entries = try? JSONDecoder().decode([Entry].self, from: data) else { continue }
            for e in entries { if let art = e.art { out[e.id] = art } }
        }
        return out
    }()

    /// Metadata for one page (0-based index), or a still default when the story has none.
    public static func art(storyID: String, pageIndex: Int) -> PageArt {
        guard let pages = metadata[storyID], pages.indices.contains(pageIndex) else { return .still }
        return pages[pageIndex]
    }

    /// File URL of the picture for a page (0-based index), or nil when there is none
    /// (personalised stories, or a bundled story not illustrated yet).
    public static func imageURL(storyID: String, pageIndex: Int) -> URL? {
        guard pageIndex >= 0 else { return nil }
        let file = "\(pageIndex + 1)"
        return Bundle.module.url(forResource: file, withExtension: "webp", subdirectory: "StoryArt/\(storyID)")
    }

    /// The library cover: the first page's picture.
    public static func coverURL(storyID: String) -> URL? { imageURL(storyID: storyID, pageIndex: 0) }
}
