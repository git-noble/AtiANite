// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NiniteMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "NiniteMacCore", targets: ["NiniteMacCore"]),
        .executable(name: "NiniteMac", targets: ["NiniteMac"])
    ],
    targets: [
        .target(
            name: "NiniteMacCore",
            resources: [
                .copy("Resources/catalog.json")
            ]
        ),
        .executableTarget(
            name: "NiniteMac",
            dependencies: ["NiniteMacCore"]
        ),
        .testTarget(
            name: "NiniteMacCoreTests",
            dependencies: ["NiniteMacCore"]
        )
    ]
)
