// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TMCCMetal",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "TMCCMetal", targets: ["TMCCMetal"])
    ],
    dependencies: [
        .package(path: "../TMCCSim")
    ],
    targets: [
        .target(
            name: "TMCCMetal",
            dependencies: ["TMCCSim"],
            path: "Sources/TMCCMetal"
        )
    ]
)
