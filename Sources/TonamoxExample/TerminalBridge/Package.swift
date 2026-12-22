// swift-tools-version: 6.0
import PackageDescription

// Standalone on purpose: the SDK's root Package.swift never sees this package,
// and it has no dependencies so it resolves offline.
let package = Package(
    name: "TerminalBridge",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
    ],
    products: [
        .library(name: "TerminalBridgeKit", targets: ["TerminalBridgeKit"]),
        // macOS only (empty elsewhere): usbmuxd client for the Mac app's iPhones tab and the helper.
        .library(name: "TerminalBridgeUSB", targets: ["TerminalBridgeUSB"]),
        .executable(name: "tonamox-bridge", targets: ["tonamox-bridge"]),
    ],
    dependencies: [],
    targets: [
        .target(name: "TerminalBridgeKit"),
        .target(name: "TerminalBridgeUSB"),
        .target(
            name: "TerminalBridgeHelper",
            dependencies: ["TerminalBridgeKit", "TerminalBridgeUSB"]
        ),
        .target(
            name: "USBMuxTestSupport",
            dependencies: ["TerminalBridgeUSB"],
            path: "Tests/USBMuxTestSupport"
        ),
        .executableTarget(
            name: "tonamox-bridge",
            dependencies: ["TerminalBridgeHelper", "TerminalBridgeKit"]
        ),
        .testTarget(
            name: "TerminalBridgeKitTests",
            dependencies: ["TerminalBridgeKit"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "TerminalBridgeHelperTests",
            dependencies: ["TerminalBridgeHelper", "TerminalBridgeKit", "TerminalBridgeUSB", "USBMuxTestSupport"]
        ),
        .testTarget(
            name: "TerminalBridgeUSBTests",
            dependencies: ["TerminalBridgeUSB", "USBMuxTestSupport"]
        ),
    ]
)
