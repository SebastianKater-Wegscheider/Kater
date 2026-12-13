// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "Player",
    platforms: [.macOS("26.0"), .iOS("26.0"), .tvOS("26.0")],
    products: [
        .library(name: "MediaCore", targets: ["MediaCore"]),
        .executable(name: "MediaPlayer", targets: ["MediaPlayer"]),
        .executable(name: "PlaybackProbe", targets: ["PlaybackProbe"])
    ],
    targets: [
        .target(name: "MediaCore"),
        .executableTarget(name: "MediaPlayer", dependencies: ["MediaCore"], exclude: ["Localizable.xcstrings"]),
        .executableTarget(name: "PlaybackProbe", dependencies: ["MediaCore"]),
        .testTarget(name: "MediaCoreTests", dependencies: ["MediaCore"])
    ]
)
