// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Hop",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "LauncherCore"),
        .executableTarget(name: "Hop", dependencies: ["LauncherCore"]),
        // Plain executable rather than XCTest, which needs full Xcode.
        .executableTarget(name: "CoreChecks", dependencies: ["LauncherCore"]),
    ]
)
