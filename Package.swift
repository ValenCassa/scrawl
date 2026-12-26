// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Scrawl",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Scrawl",
            path: "Sources/Scrawl",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
