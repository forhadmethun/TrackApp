// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TrackApp",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "TrackApp",
            path: "Sources/TrackApp"
        ),
        .testTarget(
            name: "TrackAppTests",
            dependencies: ["TrackApp"]
        ),
        // Part of the mobile app. Only here so `swift test` checks it.
        .target(
            name: "LiveSessions",
            path: "mobile/app-intents",
            sources: ["LiveSessions.swift"]
        ),
        .testTarget(
            name: "LiveSessionsTests",
            dependencies: ["LiveSessions"]
        )
    ]
)
