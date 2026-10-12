// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Sleevetug",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "TugCore", targets: ["TugCore"]),
        .executable(name: "tug", targets: ["tug"]),
        .executable(name: "Sleevetug", targets: ["Sleevetug"]),
    ],
    targets: [
        .target(name: "CTugPTY"),
        .target(name: "TugCore", dependencies: ["CTugPTY"]),
        .target(name: "TugDeck", dependencies: ["TugCore"]),
        .executableTarget(name: "tug", dependencies: ["TugCore"]),
        .executableTarget(name: "Sleevetug", dependencies: ["TugCore", "TugDeck"], resources: [.copy("Resources/deck")]),
        .testTarget(name: "TugCoreTests", dependencies: ["TugCore", "TugDeck", "tug"]),
    ],
    swiftLanguageModes: [.v5]
)
