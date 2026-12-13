// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "OnOn",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "OnOn", path: "Sources/OnOn",
                          swiftSettings: [.swiftLanguageMode(.v5)])
    ]
)
