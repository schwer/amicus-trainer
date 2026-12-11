// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AmicusKit",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "AmicusKit", targets: ["AmicusKit"]),
    ],
    targets: [
        .target(name: "AmicusKit"),
        .testTarget(name: "AmicusKitTests", dependencies: ["AmicusKit"]),
    ]
)
