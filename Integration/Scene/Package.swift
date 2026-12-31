// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Proves the shared scene of a chart from end to end: measured with the fonts of the catalogue, its SVG, the view and the PDF.
// TODO: released versions instead of the revision, once Swift-Typography has one with `FontStack`.
#if os(macOS)
let drawing: [Target.Dependency] = [
    .product(name: "ChartGraphicsSwiftUI", package: "Swift-Chart-Graphics"),
    .product(name: "ChartGraphicsExport", package: "Swift-Chart-Graphics"),
    .product(name: "DiagramKitUI", package: "Swift-DiagramKit"),
    .product(name: "VectorKit", package: "Swift-VectorKit"),
]
#else
let drawing: [Target.Dependency] = []
#endif

let package = Package(
    name: "ChartSceneClient",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(name: "Swift-Chart-Graphics", path: "../.."),
        .package(url: "https://github.com/ThorFuchs/Swift-DiagramKit.git", revision: "417ef0cb0e6b827ef4dd2ee82d9a5be2af5d255b"),
        .package(url: "https://github.com/ThorFuchs/Swift-Style-Engine.git", from: "2.0.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", revision: "ba86df0dc0f5b82e256a895ad0bea06a93168aa1"),
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", from: "0.4.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-VectorKit.git", from: "0.4.0"),
    ],
    targets: [
        .executableTarget(name: "chart-scene-proof", dependencies: [
            .product(name: "ChartGraphicsCore", package: "Swift-Chart-Graphics"),
            .product(name: "ChartGraphicsStyles", package: "Swift-Chart-Graphics"),
            .product(name: "ChartGraphicsScene", package: "Swift-Chart-Graphics"),
            .product(name: "DiagramKit", package: "Swift-DiagramKit"),
            .product(name: "DesignTokensCore", package: "Swift-Style-Engine"),
            .product(name: "Typography", package: "Swift-Typography"),
            .product(name: "FontPackSans", package: "Swift-Fonts"),
            .product(name: "FontPackLanguage", package: "Swift-Fonts"),
        ] + drawing),
    ],
    swiftLanguageModes: [.v6]
)
