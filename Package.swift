// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DDCMenuBar",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "DDCMenuBar",
            path: "Sources/DDCMenuBar"
        )
    ]
)
