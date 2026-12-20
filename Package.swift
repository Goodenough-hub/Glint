// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Glint",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "GlintCore", targets: ["GlintCore"]),
        .executable(name: "Glint", targets: ["Glint"]),
    ],
    targets: [
        .target(name: "GlintCore"),
        .executableTarget(name: "Glint", dependencies: ["GlintCore"]),
        .testTarget(name: "GlintCoreTests", dependencies: ["GlintCore"]),
    ]
)
