// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Flash",
    targets: [
        .systemLibrary(name: "CGtk", pkgConfig: "gtk4"),
        .target(name: "PlayerCore"),
        .executableTarget(
            name: "Flash", dependencies: ["PlayerCore", "CGtk"],
            swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)
