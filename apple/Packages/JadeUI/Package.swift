// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "JadeUI",
    platforms: [.iOS(.v26)],
    products: [.library(name: "JadeUI", targets: ["JadeUI"])],
    targets: [
        .target(name: "JadeUI", resources: [.process("Resources")]),
        .testTarget(name: "JadeUITests", dependencies: ["JadeUI"]),
    ]
)
