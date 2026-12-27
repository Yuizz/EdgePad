// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EdgePad",
    platforms: [.macOS("14.4")],
    targets: [
        .target(name: "EdgePadCore"),
        .executableTarget(name: "EdgePad", dependencies: ["EdgePadCore"]),
        .testTarget(name: "EdgePadCoreTests", dependencies: ["EdgePadCore"]),
    ],
    swiftLanguageModes: [.v5]
)
