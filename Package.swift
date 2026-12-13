// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Koe",
    platforms: [.macOS(.v14)],
    targets: [
        // UI や音声に依存しない純粋ロジック（テスト対象）
        .target(name: "KoeCore"),
        .executableTarget(name: "Koe", dependencies: ["KoeCore"]),
        .testTarget(name: "KoeCoreTests", dependencies: ["KoeCore"]),
    ]
)
