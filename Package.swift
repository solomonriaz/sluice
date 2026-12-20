// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "Sluice",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "SluiceCore",
            targets: ["SluiceCore"]
        )
    ],
    targets: [
        .target(
            name: "SluiceCore",
            path: "Sources/SluiceCore"
        ),
        .testTarget(
            name: "SluiceCoreTests",
            dependencies: ["SluiceCore"],
            path: "Tests/SluiceCoreTests"
        )
    ]
)
