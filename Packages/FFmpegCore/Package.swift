// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "FFmpegCore",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "FFmpegCore",
            targets: ["FFmpegCore"]
        )
    ],
    targets: [
        .target(
            name: "FFmpegCore"
        ),
        .testTarget(
            name: "FFmpegCoreTests",
            dependencies: ["FFmpegCore"]
        )
    ]
)
