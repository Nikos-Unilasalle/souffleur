// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Souffleur",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Souffleur", path: "Sources/Souffleur")
    ]
)
