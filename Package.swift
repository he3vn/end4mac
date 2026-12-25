// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "End4Mac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "End4Mac", targets: ["End4Mac"])
    ],
    targets: [
        .executableTarget(
            name: "End4Mac",
            path: "Sources/End4Mac"
        )
    ]
)
