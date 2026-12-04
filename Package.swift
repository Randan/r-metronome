// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "r-metronome",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "RMetronomeCore", targets: ["RMetronomeCore"]),
        .executable(name: "r-metronome", targets: ["RMetronomeCLI"]),
        .executable(name: "r-metronome-app", targets: ["RMetronomeApp"]),
        .executable(name: "r-metronome-sign", targets: ["RMetronomeSign"])
    ],
    targets: [
        .target(
            name: "RMetronomeCore",
            path: "Sources/RMetronomeCore"
        ),
        .target(
            name: "RMetronomeUpdates",
            path: "Sources/RMetronomeUpdates"
        ),
        .executableTarget(
            name: "RMetronomeSign",
            dependencies: ["RMetronomeUpdates"],
            path: "Sources/RMetronomeSign"
        ),
        .executableTarget(
            name: "RMetronomeCLI",
            dependencies: ["RMetronomeCore"],
            path: "Sources/RMetronomeCLI"
        ),
        .executableTarget(
            name: "RMetronomeApp",
            dependencies: ["RMetronomeCore", "RMetronomeUpdates"],
            path: "Sources/RMetronomeApp",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "RMetronomeCoreTests",
            dependencies: ["RMetronomeCore"],
            path: "Tests/RMetronomeCoreTests"
        ),
        .testTarget(
            name: "RMetronomeUpdatesTests",
            dependencies: ["RMetronomeUpdates"],
            path: "Tests/RMetronomeUpdatesTests"
        )
    ]
)
