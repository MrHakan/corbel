// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Corbel",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CorbelCore"),
        .executableTarget(name: "Corbel", dependencies: ["CorbelCore"]),
        .executableTarget(name: "CorbelCharge", dependencies: ["CorbelCore"]),
        .executableTarget(name: "CorbelLid", dependencies: ["CorbelCore"]),
        .testTarget(name: "CorbelCoreTests", dependencies: ["CorbelCore"]),
        .testTarget(name: "CorbelTests", dependencies: ["Corbel"]),
    ]
)
