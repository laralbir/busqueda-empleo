// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EmpleoRadar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "EmpleoCore", targets: ["EmpleoCore"]),
        .library(name: "EmpleoStorage", targets: ["EmpleoStorage"]),
        .library(name: "EmpleoPortals", targets: ["EmpleoPortals"]),
        .library(name: "EmpleoAI", targets: ["EmpleoAI"])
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
        .target(
            name: "EmpleoPortals",
            dependencies: ["EmpleoCore", "EmpleoStorage"]
        ),
        .target(
            name: "EmpleoAI",
            dependencies: ["EmpleoCore", "EmpleoStorage", "EmpleoPortals"],
            linkerSettings: [
                .linkedFramework("CoreText"),
                .linkedFramework("CoreGraphics")
            ]
        ),
        .testTarget(
            name: "EmpleoCoreTests",
            dependencies: ["EmpleoCore"]
        ),
        .testTarget(
            name: "EmpleoStorageTests",
            dependencies: ["EmpleoStorage", "EmpleoCore"]
        ),
        .testTarget(
            name: "EmpleoPortalsTests",
            dependencies: ["EmpleoPortals", "EmpleoCore", "EmpleoStorage"]
        ),
        .testTarget(
            name: "EmpleoAITests",
            dependencies: ["EmpleoAI", "EmpleoCore", "EmpleoStorage", "EmpleoPortals"],
            linkerSettings: [
                .linkedFramework("PDFKit")
            ]
        )
    ]
)
