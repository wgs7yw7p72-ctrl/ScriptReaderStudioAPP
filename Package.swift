// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ScriptReaderStudio",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "CoreModels", targets: ["CoreModels"]),
        .library(name: "AudioEngine", targets: ["AudioEngine"]),
        .library(name: "Services", targets: ["Services"]),
        .library(name: "StudioUI", targets: ["StudioUI"]),
        .executable(name: "ScriptReaderApp", targets: ["ScriptReaderApp"])
    ],
    targets: [
        .target(
            name: "CoreModels",
            dependencies: []
        ),
        .target(
            name: "AudioEngine",
            dependencies: ["CoreModels"]
        ),
        .target(
            name: "Services",
            dependencies: ["CoreModels"]
        ),
        .target(
            name: "StudioUI",
            dependencies: ["CoreModels", "AudioEngine", "Services"]
        ),
        .executableTarget(
            name: "ScriptReaderApp",
            dependencies: ["CoreModels", "AudioEngine", "Services", "StudioUI"]
        ),
        .testTarget(
            name: "CoreModelsTests",
            dependencies: ["CoreModels"]
        ),
        .testTarget(
            name: "AudioEngineTests",
            dependencies: ["AudioEngine", "CoreModels"]
        ),
        .testTarget(
            name: "ServicesTests",
            dependencies: ["Services", "CoreModels"]
        )
    ]
)
