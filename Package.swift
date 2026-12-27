// swift-tools-version: 6.2
import PackageDescription

/// Orbital solvers and mesh code stay optimised in debug so the test suite runs quickly.
let optimised: [SwiftSetting] = [.unsafeFlags(["-O"], .when(configuration: .debug))]

let package = Package(
    name: "Heliora",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "HelioraCore", targets: ["HelioraCore"]),
        .library(name: "HelioraMLX", targets: ["HelioraMLX"]),
        .library(name: "HelioraMetal", targets: ["HelioraMetal"]),
        .library(name: "HelioraAudio", targets: ["HelioraAudio"]),
        .library(name: "HelioraInput", targets: ["HelioraInput"]),
        .library(name: "HelioraUI", targets: ["HelioraUI"]),
        .executable(name: "HelioraApp", targets: ["HelioraApp"])
    ],
    dependencies: [
        .package(url: "https://github.com/ml-explore/mlx-swift", .upToNextMinor(from: "0.33.0"))
    ],
    targets: [
        .target(name: "HelioraCore", swiftSettings: optimised),
        // The only target that links MLX. It does array math; there is no model of any kind.
        .target(name: "HelioraMLX", dependencies: ["HelioraCore", .product(name: "MLX", package: "mlx-swift")]),
        .target(name: "HelioraMetal", dependencies: ["HelioraCore"], swiftSettings: optimised),
        .target(name: "HelioraAudio", dependencies: ["HelioraCore"], swiftSettings: optimised),
        .target(name: "HelioraInput", dependencies: ["HelioraCore"]),
        .target(name: "HelioraUI", dependencies: ["HelioraCore", "HelioraMLX", "HelioraMetal", "HelioraAudio", "HelioraInput"]),
        .executableTarget(name: "HelioraApp", dependencies: ["HelioraCore", "HelioraMetal", "HelioraUI", "HelioraMLX"]),
        .testTarget(name: "HelioraTests", dependencies: ["HelioraCore", "HelioraMLX", "HelioraMetal", "HelioraAudio", "HelioraInput", "HelioraUI"], exclude: ["Fixtures"])
    ],
    swiftLanguageModes: [.v5]
)
