// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Thock",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "Thock", path: "Sources/Thock")
    ]
)
