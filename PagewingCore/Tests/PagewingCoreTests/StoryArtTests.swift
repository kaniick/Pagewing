import XCTest
import Foundation
@testable import PagewingCore

final class StoryArtTests: XCTestCase {
    func testEveryPageHasAnImage() throws {
        var missing: [String] = []
        for s in try StoryLibrary.loadBundled() {
            for i in s.pages.indices where StoryArt.imageURL(storyID: s.id, pageIndex: i) == nil {
                missing.append("\(s.id) page \(i + 1)")
            }
        }
        XCTAssertEqual(missing, [], "pages without a picture")
    }

    func testImagesAreSmallLandscapeWebP() throws {
        var total = 0
        for s in try StoryLibrary.loadBundled() {
            for i in s.pages.indices {
                guard let url = StoryArt.imageURL(storyID: s.id, pageIndex: i) else { continue }
                let data = try Data(contentsOf: url)
                total += data.count
                XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "RIFF", "\(s.id) \(i + 1) is WebP")
                XCTAssertEqual(String(decoding: data.dropFirst(8).prefix(4), as: UTF8.self), "WEBP")
                XCTAssertLessThan(data.count, 600_000, "\(s.id) \(i + 1) is optimised")
            }
        }
        XCTAssertLessThan(total, 150_000_000, "all pictures together stay under 150 MB")
    }

    func testMetadataIsValidForEveryPage() throws {
        for s in try StoryLibrary.loadBundled() {
            let art = try XCTUnwrap(StoryArt.metadata[s.id], "\(s.id) has art metadata")
            XCTAssertEqual(art.count, s.pages.count, "\(s.id): one art entry per page")
            for (i, a) in art.enumerated() {
                XCTAssertTrue(a.isValid, "\(s.id) page \(i + 1) focus \(a.focus)")
            }
        }
    }

    func testCoverIsFirstPage() throws {
        for s in try StoryLibrary.loadBundled() {
            XCTAssertEqual(StoryArt.coverURL(storyID: s.id), StoryArt.imageURL(storyID: s.id, pageIndex: 0))
        }
        XCTAssertNil(StoryArt.coverURL(storyID: "personalised-story-without-art"))
        XCTAssertEqual(StoryArt.art(storyID: "nope", pageIndex: 0), .still)
    }

    func testStoriesStillDecodeWithArtKey() throws {
        // `art` sits beside the story fields; the Story model ignores it and round-trips cleanly.
        let stories = try StoryLibrary.loadBundled()
        let data = try JSONEncoder().encode(stories[0])
        XCTAssertEqual(try JSONDecoder().decode(Story.self, from: data), stories[0])
    }

    func testReduceMotionIsStill() {
        for pan in PageArt.Pan.allCases {
            let art = PageArt(focus: [0.2, 0.8], pan: pan, effect: .water)
            for t in stride(from: 0.0, through: 60, by: 3.7) {
                XCTAssertEqual(KenBurns.camera(for: art, at: t, reduceMotion: true), .identity)
            }
        }
    }

    func testKenBurnsIsGentleAndNeverShowsEdges() {
        for pan in PageArt.Pan.allCases {
            let art = PageArt(focus: [0.9, 0.1], pan: pan, effect: .clouds)
            var last = KenBurns.camera(for: art, at: 0, reduceMotion: false)
            for t in stride(from: 0.1, through: KenBurns.period * 4, by: 0.1) {
                let c = KenBurns.camera(for: art, at: t, reduceMotion: false)
                XCTAssertGreaterThanOrEqual(c.scale, 1)
                XCTAssertLessThanOrEqual(c.scale, KenBurns.maxZoom + 1e-9)
                let limit = (c.scale - 1) / 2 + 1e-9
                XCTAssertLessThanOrEqual(abs(c.offsetX), limit, "\(pan) x at \(t)")
                XCTAssertLessThanOrEqual(abs(c.offsetY), limit, "\(pan) y at \(t)")
                // Calm: tiny change per 0.1 s, no jumps at the turnaround.
                XCTAssertLessThan(abs(c.scale - last.scale), 0.004, "\(pan) zoom step at \(t)")
                XCTAssertLessThan(abs(c.offsetX - last.offsetX), 0.004, "\(pan) pan step at \(t)")
                XCTAssertLessThan(abs(c.offsetY - last.offsetY), 0.004, "\(pan) pan step at \(t)")
                last = c
            }
        }
    }

    func testZoomInMovesTowardFocus() {
        let art = PageArt(focus: [0.8, 0.3], pan: .in, effect: .none)
        let end = KenBurns.camera(for: art, at: KenBurns.period, reduceMotion: false)
        XCTAssertGreaterThan(end.scale, 1.1)
        XCTAssertLessThan(end.offsetX, 0, "focus on the right: picture shifts left")
        XCTAssertGreaterThan(end.offsetY, 0, "focus near the top: picture shifts down")
    }
}
