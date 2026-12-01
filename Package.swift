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
        .library(name: "EmpleoAI", targets: ["EmpleoAI"]),
        .library(name: "EmpleoDaemonCore", targets: ["EmpleoDaemonCore"]),
        .executable(name: "empleo-daemon", targets: ["empleo-daemon"]),
        .executable(name: "EmpleoRadarApp", targets: ["EmpleoRadarApp"])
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
                .linkedFramework("CoreGraphics"),
                .linkedFramework("PDFKit")
            ]
        ),
        .target(
            name: "EmpleoDaemonCore",
            dependencies: ["EmpleoCore", "EmpleoStorage", "EmpleoPortals", "EmpleoAI"],
            linkerSettings: [
                .linkedFramework("Network"),
                .linkedFramework("CryptoKit"),
                .linkedFramework("UserNotifications")
            ]
        ),
        .executableTarget(
            name: "empleo-daemon",
            dependencies: ["EmpleoCore", "EmpleoStorage", "EmpleoPortals", "EmpleoAI", "EmpleoDaemonCore"]
        ),
        .executableTarget(
            name: "EmpleoRadarApp",
            dependencies: ["EmpleoCore", "EmpleoStorage", "EmpleoPortals", "EmpleoAI", "EmpleoDaemonCore"],
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit")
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
        ),
        .testTarget(
            name: "EmpleoDaemonTests",
            dependencies: ["EmpleoDaemonCore", "EmpleoCore", "EmpleoStorage", "EmpleoPortals", "EmpleoAI"]
        )
    ]
)
