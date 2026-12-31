// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// The lower bound of Swift-Style-Engine is the reviewed version: the evidence and
// ChartTheme.styleRevision belong to its colours and fonts. Apple builds require exact faces.
// Never pin a platform package to one version here: a host may need a newer one.
#if os(macOS)
let styleTraits: Set<Package.Dependency.Trait> = ["FontResolution"]
let appleDependencies: [Package.Dependency] = [
    .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", from: "0.3.2"),
    .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", from: "0.3.1"),
]
let appleProducts: [Product] = [
    .library(name: "ChartGraphicsSwiftUI", targets: ["ChartGraphicsSwiftUI"]),
    .library(name: "ChartGraphicsExport", targets: ["ChartGraphicsExport"]),
    .library(name: "ChartGraphicsGallery", targets: ["ChartGraphicsGallery"]),
    .executable(name: "chart-gallery", targets: ["chart-gallery"]),
]
let appleTargets: [Target] = [
    .target(name: "ChartGraphicsSwiftUI", dependencies: [
        "ChartGraphicsCore", "ChartGraphicsStyles",
        .product(name: "DesignTokens", package: "Swift-Style-Engine"),
        .product(name: "DesignTokensCore", package: "Swift-Style-Engine"),
        .product(name: "DocumentStyleTokens", package: "Swift-Style-Engine"),
        .product(name: "Typography", package: "Swift-Typography"),
        .product(name: "Fonts", package: "Swift-Fonts"),
        .product(name: "ColorKit", package: "Swift-Color"),
        .product(name: "Paint", package: "Swift-Color"),
    ]),
    .target(name: "ChartGraphicsExport", dependencies: ["ChartGraphicsStyles", "ChartGraphicsSwiftUI"]),
    // The rounded style needs Inter. An app that uses it links this pack itself.
    .target(name: "ChartGraphicsGallery", dependencies: [
        "ChartGraphicsCore", "ChartGraphicsStyles", "ChartGraphicsSwiftUI",
        .product(name: "DesignTokensCore", package: "Swift-Style-Engine"),
        .product(name: "FontPackSans", package: "Swift-Fonts"),
    ]),
    .executableTarget(name: "chart-gallery", dependencies: ["ChartGraphicsCore", "ChartGraphicsStyles", "ChartGraphicsSwiftUI", "ChartGraphicsExport", "ChartGraphicsGallery"]),
    .testTarget(name: "ChartGraphicsAppleTests", dependencies: [
        "ChartGraphicsCore", "ChartGraphicsStyles", "ChartGraphicsSwiftUI", "ChartGraphicsExport", "ChartGraphicsGallery",
        .product(name: "DesignTokens", package: "Swift-Style-Engine"),
        .product(name: "DesignTokensCore", package: "Swift-Style-Engine"),
        .product(name: "DocumentStyleTokens", package: "Swift-Style-Engine"),
    ]),
]
#else
let styleTraits: Set<Package.Dependency.Trait> = []
let appleDependencies: [Package.Dependency] = []
let appleProducts: [Product] = []
let appleTargets: [Target] = []
#endif

let package = Package(
    name: "Swift-Chart-Graphics",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "ChartGraphicsCore", targets: ["ChartGraphicsCore"]),
        .library(name: "ChartGraphicsStyles", targets: ["ChartGraphicsStyles"]),
        .library(name: "ChartGraphicsScene", targets: ["ChartGraphicsScene"]),
    ] + appleProducts,
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-Style-Engine.git", from: "2.0.0", traits: styleTraits),
        .package(url: "https://github.com/ThorFuchs/Swift-Color.git", from: "0.2.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-Diagram-Catalog.git", from: "1.6.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-JSON.git", from: "2.0.0"),
        // TODO: `from: "0.4.0"` once it is released, before this is merged.
        .package(url: "https://github.com/ThorFuchs/Swift-DiagramKit.git", revision: "417ef0cb0e6b827ef4dd2ee82d9a5be2af5d255b"),
    ] + appleDependencies,
    targets: [
        .target(name: "ChartGraphicsCore", dependencies: [
            .product(name: "DiagramProfiles", package: "Swift-Diagram-Catalog"),
            .product(name: "JSON", package: "Swift-JSON"),
        ], resources: [.copy("Profiles.json"), .copy("Examples.json"), .copy("EarlierInputs.json")]),
        .target(name: "ChartGraphicsStyles", dependencies: [
            "ChartGraphicsCore",
            .product(name: "DesignTokensCore", package: "Swift-Style-Engine"),
            .product(name: "ColorKit", package: "Swift-Color"),
            .product(name: "Paint", package: "Swift-Color"),
        ]),
        // Lays a chart out in the shared scene of Swift-DiagramKit, on every platform and without Swift Charts.
        .target(name: "ChartGraphicsScene", dependencies: [
            "ChartGraphicsCore", "ChartGraphicsStyles",
            .product(name: "DiagramKit", package: "Swift-DiagramKit"),
            .product(name: "DesignTokensCore", package: "Swift-Style-Engine"),
            .product(name: "ColorKit", package: "Swift-Color"),
            .product(name: "Paint", package: "Swift-Color"),
        ]),
        .testTarget(name: "ChartGraphicsSceneTests", dependencies: [
            "ChartGraphicsCore", "ChartGraphicsStyles", "ChartGraphicsScene",
            .product(name: "DiagramKit", package: "Swift-DiagramKit"),
            .product(name: "DesignTokensCore", package: "Swift-Style-Engine"),
        ]),
        .testTarget(name: "ChartGraphicsTests", dependencies: [
            "ChartGraphicsCore", "ChartGraphicsStyles",
            .product(name: "DesignTokensCore", package: "Swift-Style-Engine"),
        ], resources: [.copy("Fixtures")]),
    ] + appleTargets,
    swiftLanguageModes: [.v6]
)
