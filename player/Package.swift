// swift-tools-version: 6.2
import PackageDescription

// One app, two sets of screens: files at the top of Sources/Asteria are shared, and each system leaves out the other's folder.
#if os(Linux)
let leftOut = (app: ["Mac"], core: ["Migration.swift"], tests: ["MigrationTests.swift"])
let system: [Target] = [.systemLibrary(name: "CGtk", pkgConfig: "gtk4")]
let gtk: [Target.Dependency] = ["CGtk"]
#else
let leftOut = (app: ["Linux"], core: [String](), tests: [String]())
let system: [Target] = []
let gtk: [Target.Dependency] = []
#endif

let package = Package(
    name: "Asteria",
    platforms: [.macOS(.v15)],
    targets: system + [
        .target(name: "PlayerCore", exclude: leftOut.core),
        .executableTarget(
            name: "Asteria", dependencies: ["PlayerCore"] + gtk, exclude: leftOut.app,
            swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "PlayerCoreTests", dependencies: ["PlayerCore"], exclude: leftOut.tests),
    ]
)
