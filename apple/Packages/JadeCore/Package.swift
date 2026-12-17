// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "JadeCore",
    platforms: [.iOS(.v26)],
    products: [.library(name: "JadeCore", targets: ["JadeCore"])],
    targets: [
        .target(name: "JadeCore", resources: [.process("Resources")]),
        .testTarget(name: "JadeCoreTests", dependencies: ["JadeCore"]),
    ]
)
