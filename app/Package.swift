// swift-tools-version: 6.2
import PackageDescription

let package = Package(name: "Limits", platforms: [.macOS(.v14)], targets: [
    .target(name: "LimitsKit"),
    .executableTarget(name: "Limits", dependencies: ["LimitsKit"]),
    .testTarget(name: "LimitsKitTests", dependencies: ["LimitsKit"])
], swiftLanguageModes: [.v6])
