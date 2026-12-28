// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WinRunner",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "Core", targets: ["Core"]),
        .executable(name: "winrunner", targets: ["CLI"]),
        .executable(name: "WinRunnerApp", targets: ["App"]),
    ],
    targets: [
        .target(name: "Core"),
        .executableTarget(name: "CLI", dependencies: ["Core"]),
        .executableTarget(name: "App", dependencies: ["Core"]),
        .testTarget(name: "CoreTests", dependencies: ["Core"]),
    ]
)
