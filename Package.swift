// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PaywallTesting",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "PaywallTesting", targets: ["PaywallTesting"])],
    targets: [
        .target(name: "PaywallTesting", resources: [.process("Resources")]),
        .testTarget(name: "PaywallTestingTests", dependencies: ["PaywallTesting"]),
    ]
)
