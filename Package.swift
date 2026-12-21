// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SSH Port Forwarding Bar",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SSH Port Forwarding Bar", targets: ["SSHPortForwardingBar"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0"),
    ],
    targets: [
        .executableTarget(name: "SSHPortForwardingBar", dependencies: ["Sparkle"]),
        .testTarget(name: "SSHPortForwardingBarTests", dependencies: ["SSHPortForwardingBar"]),
    ]
)
