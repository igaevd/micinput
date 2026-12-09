// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "micinput",
    platforms: [.macOS("26.0")],
    targets: [
        // Rules, Core Audio access and the names both processes share. No AppKit.
        .target(name: "MicinputCore"),
        // The background helper: Core Audio and Foundation only, so it stays small.
        .executableTarget(name: "micinputd", dependencies: ["MicinputCore"]),
        // The settings window and the pop-up. Runs only while one of them is on screen.
        .executableTarget(name: "micinput", dependencies: ["MicinputCore"]),
        .testTarget(name: "MicinputCoreTests", dependencies: ["MicinputCore"]),
    ]
)
