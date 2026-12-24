// swift-tools-version: 6.4
import PackageDescription
let package = Package(name: "proto", platforms: [.macOS(.v15)],
    dependencies: [.package(url: "https://github.com/ThorFuchs/Swift-Graph-Graphics.git", exact: "0.1.0")],
    targets: [.executableTarget(name: "proto", dependencies: [
        .product(name: "GraphGraphicsPDF", package: "Swift-Graph-Graphics"), .product(name: "GraphGraphicsCore", package: "Swift-Graph-Graphics")])])
