// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "OneShoot",
    platforms: [.macOS(.v14)],
    targets: [
        // Modèle, rendu et stockage : sans interface, donc testable.
        .target(name: "OneShootCore"),
        .executableTarget(name: "OneShoot", dependencies: ["OneShootCore"]),
        .testTarget(name: "OneShootCoreTests", dependencies: ["OneShootCore"]),
        .testTarget(name: "OneShootAppTests", dependencies: ["OneShoot", "OneShootCore"]),
    ]
)
