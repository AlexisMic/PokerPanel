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
        .target(name: "PokerCore", dependencies: ["PokerSolver"]),
        // Solver de GTO: só cálculo numérico, sem dependências. Otimizado também em debug, onde seria ~50x mais lento.
        .target(name: "PokerSolver", swiftSettings: [.unsafeFlags(["-Ounchecked"], .when(configuration: .debug))]),
        .executableTarget(name: "ggtool", dependencies: ["PokerCore", "PokerSolver"]),
        .testTarget(
            name: "PokerCoreTests",
            dependencies: ["PokerCore", "PokerSolver"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
