// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "EditMouse",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "EditMouseCore"),
        .executableTarget(name: "EditMouse", dependencies: ["EditMouseCore"]),
        // Logic checks for the matcher and settings file. Run: swift run EditMouseChecks
        // (A plain executable, because the Command Line Tools ship without the test macros.)
        .executableTarget(name: "EditMouseChecks", dependencies: ["EditMouseCore"]),
    ]
)
