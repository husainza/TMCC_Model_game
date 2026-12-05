// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TMCCSim",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "TMCCSim", targets: ["TMCCSim"])
    ],
    targets: [
        .target(
            name: "TMCCSim",
            path: "Sources/TMCCSim"
        ),
        .testTarget(
            name: "TMCCSimTests",
            dependencies: ["TMCCSim"],
            path: "Tests/TMCCSimTests"
        )
    ]
)
