// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EmpleoRadar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "EmpleoCore", targets: ["EmpleoCore"]),
        .library(name: "EmpleoStorage", targets: ["EmpleoStorage"])
    ],
    targets: [
        .target(
            name: "EmpleoCore",
            dependencies: []
        ),
        .target(
            name: "EmpleoStorage",
            dependencies: ["EmpleoCore"],
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("Security")
            ]
        ),
        .testTarget(
            name: "EmpleoCoreTests",
            dependencies: ["EmpleoCore"]
        ),
        .testTarget(
            name: "EmpleoStorageTests",
            dependencies: ["EmpleoStorage", "EmpleoCore"]
        )
    ]
)
