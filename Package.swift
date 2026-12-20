// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "BarLens",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "BarLensCore", targets: ["BarLensCore"]),
        .executable(name: "BarLens", targets: ["BarLens"]),
    ],
    targets: [
        .target(name: "BarLensCore"),
        .executableTarget(name: "BarLens", dependencies: ["BarLensCore"]),
        .testTarget(name: "BarLensCoreTests", dependencies: ["BarLensCore"]),
    ]
)
