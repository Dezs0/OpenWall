// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OpenWall",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "OpenWall",
            path: "Sources/OpenWall"
        )
    ]
)
