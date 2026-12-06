// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "Just",
    // minimum deployment targets of the current Xcode (27)
    platforms: [
        .iOS(.v15),
        .macOS(.v12),
        .tvOS(.v15),
        .watchOS(.v9),
        .visionOS(.v1)
    ],
    products: [
        .library(name: "Just", targets: ["Just"])
    ],
    targets: [
        .target(
            name: "Just",
            swiftSettings: [
                .enableUpcomingFeature("NonisolatedNonsendingByDefault")
            ]
        ),
        .testTarget(name: "JustTests", dependencies: ["Just"], exclude: ["elon.jpg"])
    ]
)
