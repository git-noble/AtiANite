// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AtiaNite",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "AtiaNiteCore", targets: ["AtiaNiteCore"]),
        .executable(name: "AtiaNite", targets: ["AtiaNite"])
    ],
    targets: [
        .target(
            name: "AtiaNiteCore",
            resources: [
                .copy("Resources/catalog.json")
            ]
        ),
        .executableTarget(
            name: "AtiaNite",
            dependencies: ["AtiaNiteCore"]
        ),
        .testTarget(
            name: "AtiaNiteCoreTests",
            dependencies: ["AtiaNiteCore"]
        )
    ]
)
