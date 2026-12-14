// swift-tools-version: 6.3
import PackageDescription

// Only used in a scratch directory with the local, checked native package.
let package = Package(
    name: "KaterNativeTests",
    platforms: [.macOS("26.0")],
    dependencies: [.package(path: "MPVUI")],
    targets: [
        .target(name: "MediaCore"),
        .target(name: "MPVPlayback", dependencies: ["MediaCore", .product(name: "MPVUI", package: "MPVUI")]),
        .testTarget(name: "MediaCoreTests", dependencies: ["MediaCore"]),
        .testTarget(name: "NativeTests", dependencies: ["MediaCore", "MPVPlayback"])
    ]
)
