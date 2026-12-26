// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GuidanceEngine",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "GuidanceEngine", targets: ["GuidanceEngine"])],
    targets: [
        .target(name: "GuidanceEngine"),
        .testTarget(name: "GuidanceEngineTests", dependencies: ["GuidanceEngine"]),
    ]
)
