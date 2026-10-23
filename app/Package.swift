// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BuildBeacon",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "BeaconCore", targets: ["BeaconCore"]),
        .executable(name: "beacon", targets: ["beacon"]),
        .executable(name: "BuildBeacon", targets: ["BuildBeacon"]),
    ],
    targets: [
        .target(name: "CBeaconPTY"),
        .target(name: "BeaconCore", dependencies: ["CBeaconPTY"]),
        .executableTarget(name: "beacon", dependencies: ["BeaconCore"]),
        .executableTarget(name: "BuildBeacon", dependencies: ["BeaconCore"]),
        .testTarget(name: "BeaconCoreTests", dependencies: ["BeaconCore", "beacon"]),
    ],
    swiftLanguageModes: [.v5]
)
