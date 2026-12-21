// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SSH Port Forwarding Bar",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SSH Port Forwarding Bar", targets: ["Porti"]),
    ],
    targets: [
        .executableTarget(name: "Porti"),
        .testTarget(name: "PortiTests", dependencies: ["Porti"]),
    ]
)
