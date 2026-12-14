// swift-tools-version:5.9
import PackageDescription

// Pure logic for Tezgah AR: polygon / mesh data, measurement, pricing, brand + catalog models,
// WhatsApp quote message. Only Swift stdlib + Foundation (no simd, ARKit, RealityKit, UIKit),
// so it builds and tests with `swift test` on macOS (and Linux).
let package = Package(
    name: "TezgahCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "TezgahCore", targets: ["TezgahCore"]),
    ],
    targets: [
        .target(name: "TezgahCore"),
        .testTarget(name: "TezgahCoreTests", dependencies: ["TezgahCore"]),
    ]
)
