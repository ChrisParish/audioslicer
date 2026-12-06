// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AudioSlicer",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "AudioSlicer", path: "Sources/AudioSlicer"),
        .testTarget(name: "AudioSlicerTests", dependencies: ["AudioSlicer"], path: "Tests/AudioSlicerTests"),
    ]
)
