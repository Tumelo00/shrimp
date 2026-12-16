// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Shrimp", platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Shrimp"),
        .testTarget(name: "ShrimpTests", dependencies: ["Shrimp"])
    ]
)
