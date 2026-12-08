// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PokeBattleKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "PokeBattleKit", targets: ["PokeBattleKit"]),
        .library(name: "PokeBattleCore", targets: ["PokeBattleCore"]),
        .library(name: "PokeBattleAI", targets: ["PokeBattleAI"]),
        .library(name: "PokeBattleMultiplayer", targets: ["PokeBattleMultiplayer"]),
    ],
    targets: [
        .target(name: "PokeBattleCore"),
        .target(
            name: "PokeBattleAI",
            dependencies: ["PokeBattleCore"],
            resources: [.copy("Resources/strength-ratings.json")]
        ),
        .target(name: "PokeBattleMultiplayer", dependencies: ["PokeBattleCore"]),
        .target(
            name: "PokeBattleKit",
            dependencies: ["PokeBattleCore", "PokeBattleAI", "PokeBattleMultiplayer"]
        ),
        .testTarget(
            name: "PokeBattleKitTests",
            dependencies: ["PokeBattleCore", "PokeBattleAI", "PokeBattleMultiplayer"],
            path: "Tests/PokeBattleKitTests",
            resources: [.copy("Resources/pokeapi-snapshot.json")]
        ),
    ]
)
