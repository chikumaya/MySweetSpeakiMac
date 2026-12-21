// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MySweetSpeakiMac",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "MySweetSpeaki", targets: ["MySweetSpeaki"])
    ],
    targets: [
        .target(
            name: "SpeakiCore",
            path: "Sources/Core"
        ),
        .executableTarget(
            name: "MySweetSpeaki",
            dependencies: ["SpeakiCore"],
            path: "Sources/App"
        )
    ]
)
