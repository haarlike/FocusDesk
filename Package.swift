// swift-tools-version: 5.10
import PackageDescription

let package = Package(name: "FocusDesk", platforms: [.macOS(.v14)], targets: [
    .executableTarget(name: "FocusDesk", resources: [.copy("Translations")]),
    .testTarget(name: "FocusDeskTests", dependencies: ["FocusDesk"])
])
