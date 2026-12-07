// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TallerCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "TallerCore", targets: ["TallerCore"]),
        .executable(name: "taller-hook", targets: ["taller-hook"]),
    ],
    targets: [
        .target(name: "TallerCore"),
        .executableTarget(name: "taller-hook", dependencies: ["TallerCore"]),
        .testTarget(name: "TallerCoreTests", dependencies: ["TallerCore"]),
    ]
)
