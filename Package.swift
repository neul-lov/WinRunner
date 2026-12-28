// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WinRunner",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "Core", targets: ["Core"]),
        .executable(name: "winrunner", targets: ["CLI"]),
        .executable(name: "WinRunnerApp", targets: ["App"]),
        .executable(name: "WinRunnerLauncher", targets: ["Launcher"]),
    ],
    targets: [
        .target(name: "Core"),
        .executableTarget(name: "CLI", dependencies: ["Core"]),
        .executableTarget(name: "App", dependencies: ["Core"]),
        .executableTarget(name: "Launcher"),
        .testTarget(name: "CoreTests", dependencies: ["Core"]),
    ]
)
