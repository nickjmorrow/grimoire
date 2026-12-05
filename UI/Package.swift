// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GrimoireUI",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "GrimoireUI", targets: ["GrimoireUI"])],
    dependencies: [.package(path: "../Core"), .package(url: "https://github.com/nickjmorrow/shared-ui", from: "0.5.12")],
    targets: [
        .target(name: "GrimoireUI",
                dependencies: [.product(name: "GrimoireCore", package: "Core"), .product(name: "SharedUI", package: "shared-ui")],
                resources: [.process("Resources")],
                swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "GrimoireUITests", dependencies: ["GrimoireUI", .product(name: "SharedUI", package: "shared-ui")], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
