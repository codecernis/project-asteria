// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Asteria",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "PlayerCore"),
        .executableTarget(
            name: "Asteria", dependencies: ["PlayerCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "PlayerCoreTests", dependencies: ["PlayerCore"]),
    ]
)
