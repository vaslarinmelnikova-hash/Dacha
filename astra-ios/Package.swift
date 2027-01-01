// swift-tools-version: 5.10
import PackageDescription

// Keep the command, gesture and dial logic testable without a camera or iOS SDK.
let package = Package(
    name: "AstraCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    targets: [
        .target(name: "AstraCore", path: "ASTRA/Core"),
        .testTarget(name: "AstraCoreTests", dependencies: ["AstraCore"], path: "Tests")
    ]
)
