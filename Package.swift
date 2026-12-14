// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "Kater",
    platforms: [.macOS("26.0"), .iOS("26.0"), .tvOS("26.0")],
    products: [
        .library(name: "MediaCore", targets: ["MediaCore"]),
        .library(name: "MPVPlayback", targets: ["MPVPlayback"]),
        .executable(name: "Kater", targets: ["MediaPlayer"]),
        .executable(name: "PlaybackProbe", targets: ["PlaybackProbe"])
    ],
    dependencies: [
        .package(url: "https://github.com/LePips/MPVUI", exact: "0.11.0")
    ],
    targets: [
        .target(name: "MediaCore"),
        .target(name: "MPVPlayback", dependencies: ["MediaCore", .product(name: "MPVUI", package: "MPVUI")]),
        .executableTarget(name: "MediaPlayer", dependencies: ["MediaCore", "MPVPlayback"], exclude: ["Localizable.xcstrings"]),
        .executableTarget(name: "PlaybackProbe", dependencies: ["MediaCore"]),
        .testTarget(name: "MediaCoreTests", dependencies: ["MediaCore"]),
        .testTarget(name: "MPVTests", dependencies: ["MPVPlayback", "MediaCore"])
    ]
)
