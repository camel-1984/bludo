// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Bludo",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(name: "Bludo"),
        .testTarget(name: "BludoTests", dependencies: ["Bludo"])
    ],
    swiftLanguageModes: [.v6]
)
