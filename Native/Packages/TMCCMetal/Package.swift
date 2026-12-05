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
    targets: [
        .target(
            name: "TMCCMetal",
            path: "Sources/TMCCMetal"
            // Xcode compiles `.metal` files under this target into the module library.
        )
    ]
)
