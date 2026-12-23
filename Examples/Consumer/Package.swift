// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// A client outside the package. It sees public products only.
let package = Package(
    name: "Consumer",
    platforms: [.macOS(.v15)],
    dependencies: [.package(name: "Swift-Chart-Graphics", path: "../..")],
    targets: [
        .executableTarget(name: "Consumer", dependencies: [
            .product(name: "ChartGraphicsCore", package: "Swift-Chart-Graphics"),
            .product(name: "ChartGraphicsStyles", package: "Swift-Chart-Graphics"),
            .product(name: "ChartGraphicsSwiftUI", package: "Swift-Chart-Graphics", condition: .when(platforms: [.macOS])),
            .product(name: "ChartGraphicsExport", package: "Swift-Chart-Graphics", condition: .when(platforms: [.macOS])),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
