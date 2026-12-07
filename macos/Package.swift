// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "DryPackages",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "DryCore", targets: ["DryCore"]),
        .library(name: "DryAppUI", targets: ["DryAppUI"])
    ],
    targets: [
        .target(
            name: "DryCore",
            path: "Sources/DryCore",
            resources: [
                .process("Resources")
            ]
        ),
        .target(
            name: "DryAppUI",
            dependencies: ["DryCore"],
            path: "Sources/DryAppUI"
        ),
        .testTarget(
            name: "DryCoreTests",
            dependencies: ["DryCore"],
            path: "Tests/DryCoreTests"
        ),
        .testTarget(
            name: "DryAppUITests",
            dependencies: ["DryCore", "DryAppUI"],
            path: "Tests/DryAppUITests"
        )
    ]
)
