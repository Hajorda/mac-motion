// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "MacMotion",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "MotionCore", linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "MacMotion", dependencies: ["MotionCore"]),
        .testTarget(name: "MotionCoreTests", dependencies: ["MotionCore"]),
    ]
)
