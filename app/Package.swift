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
        // What the app and its widget extension both draw and pass to each other.
        .target(name: "TugLive", dependencies: ["TugCore"]),
        // The Live Activity's widget extension. build-app.sh puts it in Sleevetug.app/Contents/PlugIns.
        .executableTarget(name: "SleevetugLive", dependencies: ["TugCore", "TugLive"],
                          swiftSettings: [.unsafeFlags(["-application-extension"])],
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]),
        .executableTarget(name: "tug", dependencies: ["TugCore"]),
        .executableTarget(name: "Sleevetug", dependencies: ["TugCore", "TugDeck", "TugLive"], resources: [.copy("Resources/deck")]),
        .testTarget(name: "TugCoreTests", dependencies: ["TugCore", "TugDeck", "tug"]),
    ],
    swiftLanguageModes: [.v5]
)
