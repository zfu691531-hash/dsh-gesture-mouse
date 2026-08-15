// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GestureMouse",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "GestureMouse", targets: ["GestureMouse"]),
    ],
    targets: [
        .executableTarget(
            name: "GestureMouse",
            path: "Sources/GestureMouse",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
