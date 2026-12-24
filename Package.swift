// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// The development revision provides DiagramProfile.v1. Qualify a compatible
// tagged release before publishing the consumer. Apple builds require exact faces.
#if os(macOS)
let styleTraits: Set<Package.Dependency.Trait> = ["FontResolution"]
let appleDependencies: [Package.Dependency] = [
    .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", "0.3.2"..<"0.4.0"),
    .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", "0.3.1"..<"0.4.0"),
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
        .product(name: "DesignTokens", package: "Swift-Styles"),
        .product(name: "DocumentStyleTokens", package: "Swift-Styles"),
        .product(name: "Typography", package: "Swift-Typography"),
        .product(name: "Fonts", package: "Swift-Fonts"),
        .product(name: "ColorKit", package: "Swift-Color"),
    ]),
    .target(name: "ChartGraphicsExport", dependencies: ["ChartGraphicsSwiftUI"]),
    .target(name: "ChartGraphicsGallery", dependencies: ["ChartGraphicsCore", "ChartGraphicsStyles", "ChartGraphicsSwiftUI"]),
    .executableTarget(name: "chart-gallery", dependencies: ["ChartGraphicsCore", "ChartGraphicsStyles", "ChartGraphicsSwiftUI", "ChartGraphicsExport", "ChartGraphicsGallery"]),
    .testTarget(name: "ChartGraphicsAppleTests", dependencies: [
        "ChartGraphicsCore", "ChartGraphicsStyles", "ChartGraphicsSwiftUI", "ChartGraphicsExport", "ChartGraphicsGallery",
        .product(name: "DesignTokens", package: "Swift-Styles"),
        .product(name: "DocumentStyleTokens", package: "Swift-Styles"),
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
    ] + appleProducts,
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-Styles.git",
                 revision: "97ef93e4a77dd6d27c8fa0210e838748645e915f", traits: styleTraits),
        .package(url: "https://github.com/ThorFuchs/Swift-Color.git", from: "0.2.0"),
    ] + appleDependencies,
    targets: [
        .target(name: "ChartGraphicsCore", resources: [.copy("Profiles.json"), .copy("Contracts.json")]),
        .target(name: "ChartGraphicsStyles", dependencies: [
            "ChartGraphicsCore",
            .product(name: "DesignTokensCore", package: "Swift-Styles"),
            .product(name: "ColorKit", package: "Swift-Color"),
        ]),
        .testTarget(name: "ChartGraphicsTests", dependencies: [
            "ChartGraphicsCore", "ChartGraphicsStyles",
            .product(name: "DesignTokensCore", package: "Swift-Styles"),
        ], resources: [.copy("Fixtures")]),
    ] + appleTargets,
    swiftLanguageModes: [.v6]
)
