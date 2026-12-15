// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MyNotch",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "MyNotchCore", targets: ["MyNotchCore"]),
        .executable(name: "MyNotch", targets: ["MyNotch"]),
    ],
    targets: [
        .target(name: "MyNotchCore", path: "Sources/MyNotchCore"),
        .executableTarget(name: "MyNotch", dependencies: ["MyNotchCore"], path: "Sources/MyNotch"),
        .executableTarget(name: "MyNotchTestRunner", dependencies: ["MyNotchCore"], path: "Sources/MyNotchTestRunner"),
    ]
)
