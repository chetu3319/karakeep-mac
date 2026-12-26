// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "KarakeepKit",
    platforms: [.macOS(.v27), .iOS(.v26)],
    products: [
        .library(name: "KarakeepKit", targets: ["KarakeepKit"]),
    ],
    targets: [
        .target(
            name: "KarakeepKit",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "KarakeepKitTests",
            dependencies: ["KarakeepKit"],
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
