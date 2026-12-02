// swift-tools-version: 5.9
import PackageDescription

let settings: [SwiftSetting] = [
    .enableExperimentalFeature("StrictConcurrency"),
    .enableUpcomingFeature("BareSlashRegexLiterals")
]

let package = Package(
    name: "HearthKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macCatalyst(.v17), .watchOS(.v10)],
    products: [
        .library(name: "HearthUI", targets: ["HearthUI"]),
        // What the phone and the watch say to each other, which is all of the package the watch app is built from.
        .library(name: "HearthWatchLink", targets: ["HearthWatchLink"])
    ],
    targets: [
        .target(name: "HearthCore", swiftSettings: settings),
        .target(name: "HearthWatchLink", swiftSettings: settings),
        .target(name: "HearthData", dependencies: ["HearthCore", "HearthWatchLink"], swiftSettings: settings),
        .target(name: "HearthDomain", dependencies: ["HearthData", "HearthCore", "HearthWatchLink"], swiftSettings: settings),
        .target(
            name: "HearthUI",
            dependencies: ["HearthDomain", "HearthCore", "HearthWatchLink"],
            resources: [.process("Resources")],
            swiftSettings: settings
        ),
        .testTarget(name: "HearthWatchLinkTests", dependencies: ["HearthWatchLink"], swiftSettings: settings),
        .testTarget(name: "HearthDataTests", dependencies: ["HearthData"], swiftSettings: settings),
        .testTarget(name: "HearthDomainTests", dependencies: ["HearthDomain"], swiftSettings: settings),
        .testTarget(name: "HearthUITests", dependencies: ["HearthUI", "HearthDomain"], swiftSettings: settings)
    ]
)
