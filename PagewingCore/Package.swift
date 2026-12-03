// swift-tools-version: 6.0
// PagewingCore: the app's logic with no UI, so it builds and tests on Linux and macOS
// as well as inside the iOS app (models, story library, word tracking, rewards,
// progression, content safety and the AI story generator).
import PackageDescription

let package = Package(
    name: "PagewingCore",
    platforms: [.iOS("26.0"), .macOS("15.0")],
    products: [
        .library(name: "PagewingCore", targets: ["PagewingCore"])
    ],
    targets: [
        .target(
            name: "PagewingCore",
            resources: [.copy("Stories"), .copy("StoryArt")]
        ),
        .testTarget(
            name: "PagewingCoreTests",
            dependencies: ["PagewingCore"]
        )
    ],
    swiftLanguageModes: [.v6]
)
