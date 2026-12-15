// swift-tools-version: 6.2
import PackageDescription

/// A warning fails the build, here as in CI: fix it where it shows up (AGENTS.md).
let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "Neiro",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v15),
        .iOS(.v18)
    ],
    products: [
        .library(name: "YTMKit", targets: ["YTMKit"])
    ],
    targets: [
        // Everything that talks to YouTube Music. No UI, so `swift test` runs without the app.
        .target(name: "YTMKit", resources: [.copy("Resources/ejs")], swiftSettings: strict),
        .executableTarget(
            name: "Neiro",
            dependencies: ["YTMKit"],
            resources: [.process("Resources")],
            swiftSettings: strict
        ),
        .testTarget(
            name: "NeiroTests",
            dependencies: ["Neiro", "YTMKit"],
            swiftSettings: strict
        ),
        .testTarget(
            name: "YTMKitTests",
            dependencies: ["YTMKit"],
            resources: [.copy("Fixtures")],
            swiftSettings: strict
        )
    ]
)
