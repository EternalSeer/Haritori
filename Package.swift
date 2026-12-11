// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Haritori",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "Haritori", path: "Sources/Haritori", swiftSettings: [.swiftLanguageMode(.v5)])]
)
