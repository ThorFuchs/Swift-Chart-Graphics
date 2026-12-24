// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ColorKit
import DesignTokensCore
import Foundation

/// Swift-Color's sRGB codec under a name that cannot collide with the platform's `RGBColor`.
public typealias ChartRGB = ColorKit.RGBColor

public enum ChartThemeError: Error, Equatable, Sendable {
    case invalidRole(String)
    case incompletePalette
    case paletteOverflow(requested: Int, available: Int)
    case unverifiedFace(String)
    case invalidScale(String)
    case missingAsset(String)
}

/// Every request makes a profile choice. No local theme defaults or palette cycling.
public struct ChartTheme: Sendable {
    public enum Context: String, Sendable, CaseIterable {
        case standard, editorial, midnight
        public var modifiers: [String: String] {
            self == .standard ? [:] : ["theme": rawValue]
        }
    }

    public let profile: DiagramProfile
    public let context: Context
    public let bindings: StyleBindings
    public let theme: PortableTheme
    public let background: ChartRGB
    public let label: ChartRGB
    public let stroke: ChartRGB
    public let areaFill: ChartRGB
    /// Theme tokens that `StyleBindings` does not bind yet, read by their explicit path.
    public let muted: ChartRGB
    public let missing: ChartRGB
    public let strokeWidthPoints: Double
    /// How filled marks look. Missing tokens keep the plain drawing.
    public struct Surface: Sendable {
        public var radius = 0.0, gap = 0.0, gradient = 0.0
        public var isPlain: Bool { radius == 0 && gap == 0 && gradient == 0 }
    }
    public let surface: Surface
    private let colors: [ChartRGB]
    private let sequential: ColorGradient
    private let diverging: ColorGradient

    /// The Swift-Styles revision in `Package.swift`. It belongs to every render key.
    public static let styleRevision = "97ef93e4a77dd6d27c8fa0210e838748645e915f"
    /// Swift-Color palettes behind the quantitative scales. A theme context never changes them.
    public static let sequentialPalette = "sequential.teal"
    public static let divergingPalette = "diverging.blue-orange"

    public init(profile: DiagramProfile, context: Context) throws {
        try self.init(profile: profile, context: context, bindings: profile.styleBindings(), resolver: Self.prototypeResolver() ?? profile.resolver(), palettes: .bundled())
    }

    /// Prototype only: a DTCG resolver file in place of the profile's own.
    static func prototypeResolver() throws -> DTCGResolver? {
        try ProcessInfo.processInfo.environment["CHART_TOKENS"].map { try DTCGResolver(data: Data(contentsOf: URL(fileURLWithPath: $0))) }
    }

    /// The parts of a style one by one, so tests can leave some out.
    init(profile: DiagramProfile, context: Context, bindings map: StyleBindings, resolver: DTCGResolver, palettes: PaletteCatalog) throws {
        let tokens = try resolver.resolveStrict(context: context.modifiers)
        func color(_ role: String) throws -> ChartRGB {
            guard let path = map.roleBindings[role], let value = tokens.color(path) else {
                throw ChartThemeError.invalidRole(role)
            }
            return value
        }
        for path in map.typographyRoles where tokens.typography(path) == nil {
            throw ChartThemeError.invalidRole(path.description)
        }
        guard let path = map.roleBindings["strokeWidth"], let px = tokens.dimension(path),
              px.isFinite, px > 0 else { throw ChartThemeError.invalidRole("strokeWidth") }
        let resolved = map.categoricalPalette(in: tokens)
        guard !resolved.isEmpty, resolved.count == map.palette.categorical.count else {
            throw ChartThemeError.incompletePalette
        }
        self.profile = profile
        self.context = context
        self.bindings = map
        self.theme = tokens
        self.background = try color("background")
        self.label = try color("labelColor")
        self.stroke = try color("stroke")
        self.areaFill = try color("areaFill")
        func token(_ path: TokenPath) throws -> ChartRGB {
            guard let value = tokens.color(path) else { throw ChartThemeError.invalidRole(path.description) }
            return value
        }
        self.muted = try token("semantic.color.muted")
        self.missing = try token("semantic.color.missing")
        self.sequential = try Self.gradient(Self.sequentialPalette, .sequential, palettes)
        self.diverging = try Self.gradient(Self.divergingPalette, .diverging, palettes)
        self.strokeWidthPoints = px * 72 / 96
        self.surface = Surface(radius: (tokens.dimension("component.mark.radius") ?? 0) * 72 / 96,
                               gap: (tokens.dimension("component.mark.gap") ?? 0) * 72 / 96,
                               gradient: tokens.number("component.mark.gradient") ?? 0)
        self.colors = resolved
    }

    public func categorical(count: Int) throws -> [ChartRGB] {
        guard (0...colors.count).contains(count) else {
            throw ChartThemeError.paletteOverflow(requested: count, available: colors.count)
        }
        return Array(colors.prefix(count))
    }

    private static func gradient(_ id: String, _ kind: ColorPalette.Kind, _ palettes: PaletteCatalog) throws -> ColorGradient {
        let palette = try palettes.palette(id)
        let values = try palette.values(in: ColorCatalog.bundled()).compactMap(\.srgb)
        guard palette.kind == kind, values.count == palette.members.count, values.count >= 2,
              kind != .diverging || palette.centerIndex == values.count / 2 else { throw ChartThemeError.invalidScale(id) }
        return try ColorGradient(stops: values.enumerated().map {
            .init(ColorKit.Color($1), at: Double($0) / Double(values.count - 1))
        })
    }

    private static func sample(_ gradient: ColorGradient, _ position: Double) throws -> ChartRGB {
        // Straight lines between sRGB colours in OKLab can leave sRGB by rounding only.
        let color = gradient.sample(at: position).color
        let c = color.components(in: .srgb).map { min(1, max(0, $0)) }
        return ChartRGB(red: c[0], green: c[1], blue: c[2])
    }

    /// The colour of one plan role. Unknown slots fail; nothing is repeated or invented.
    public func color(_ role: ColorRole) throws -> ChartRGB {
        switch role {
        case .area: areaFill
        case .label: label
        case .stroke: stroke
        case .background: background
        case .muted: muted
        case .missing: missing
        case .categorical(let slot): try categorical(count: slot + 1)[slot]
        case .sequential(let t): try Self.sample(sequential, t)
        case .diverging(let t): try Self.sample(diverging, (t + 1) / 2)
        case .contrast(let fill):
            try Self.contrast(label, color(fill)) >= Self.contrast(background, color(fill)) ? label : background
        }
    }

    /// WCAG contrast ratio of two opaque colours.
    public static func contrast(_ a: ChartRGB, _ b: ChartRGB) -> Double {
        ColorDifference.contrastRatio(ColorKit.Color(a), ColorKit.Color(b))
    }

    /// Resolves every colour of a plan before anything is drawn.
    public func palette(for plan: ChartPlan) throws -> [ColorRole: ChartRGB] {
        _ = try categorical(count: plan.categoricalCount)
        var out: [ColorRole: ChartRGB] = [:]
        for role in plan.colorRoles.union([.area, .label, .stroke, .background, .muted, .missing]) { out[role] = try color(role) }
        return out
    }

    /// The theme path of a text role.
    public static func typographyPath(_ role: TextRole) -> TokenPath { TokenPath("component.\(role.rawValue).typography") }
}
