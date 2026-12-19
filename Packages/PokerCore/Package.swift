// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PokerCore",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "PokerCore", targets: ["PokerCore"]),
        .executable(name: "ggtool", targets: ["ggtool"]),
    ],
    targets: [
        // Domain/, Parser/ e Stats/ são pastas do mesmo target. Só Foundation.
        .target(name: "PokerCore"),
        .executableTarget(name: "ggtool", dependencies: ["PokerCore"]),
        .testTarget(
            name: "PokerCoreTests",
            dependencies: ["PokerCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
