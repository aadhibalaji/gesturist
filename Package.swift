// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "GestureCV",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "GestureEngine", targets: ["GestureEngine"]),
        .library(name: "ActionBridge", targets: ["ActionBridge"]),
        .executable(name: "GestureControlApp", targets: ["GestureControlApp"]),
        .executable(name: "gesture-record", targets: ["gesture-record"])
    ],
    targets: [
        .target(
            name: "GestureEngine",
            path: "Sources/GestureEngine"
        ),
        .target(
            name: "ActionBridge",
            path: "Sources/ActionBridge"
        ),
        .executableTarget(
            name: "GestureControlApp",
            dependencies: ["GestureEngine", "ActionBridge"],
            path: "Sources/App"
        ),
        .executableTarget(
            name: "gesture-record",
            dependencies: ["GestureEngine"],
            path: "Tools/gesture-record"
        ),
        .testTarget(
            name: "GestureEngineTests",
            dependencies: ["GestureEngine", "ActionBridge"],
            path: "Tests/GestureEngineTests"
        )
    ]
)
