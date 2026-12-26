// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "Strata", platforms: [.macOS(.v14)], targets: [
    .executableTarget(name: "Strata"),
    .testTarget(name: "StrataTests", dependencies: ["Strata"])
])
