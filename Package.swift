// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DockPinned",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "DockCore"),
        .executableTarget(name: "DockPinned", dependencies: ["DockCore"]),
        .testTarget(name: "DockCoreTests", dependencies: ["DockCore"]),
    ],
    swiftLanguageModes: [.v5]
)
