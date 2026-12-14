// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "hovrly-swift",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Hovrly",
            path: "Sources/Hovrly",
            exclude: ["Resources/AppIcon.icns"],
            resources: [
                .copy("Resources/Cities.json")
            ]
        )
    ]
)
