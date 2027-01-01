// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ColorKit
import DesignTokensCore

/// Swift-Color's sRGB codec under a name that cannot collide with the platform's `RGBColor`.
public typealias ChartRGB = ColorKit.RGBColor

public enum ChartThemeError: Error, Equatable, Sendable {
    case invalidRole(String)
    case incompletePalette
    case paletteOverflow(requested: Int, available: Int)
    case unverifiedFace(String)
    /// The style has no colour for this role, because it was made without chart scales.
    case unsupportedStyle(role: String)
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
    public internal(set) var background: ChartRGB
    public internal(set) var label: ChartRGB
    public internal(set) var stroke: ChartRGB
    public internal(set) var areaFill: ChartRGB
    /// Swift-Style-Engine' colours for quantities, missing values and help lines, or `nil`.
    public let scales: ChartScales?
    public internal(set) var strokeWidthPoints: Double
    /// Corners, gaps and gradient of filled marks in CSS pixels. `diagram-v1` is plain.
    public internal(set) var shape: DiagramShape
    /// The categories in their order. `styled(_:)` puts the colours of the host first.
    var colors: [ChartRGB]
    /// The scales of `styled(_:)`, or `nil` for those of Swift-Style-Engine.
    var own: OwnScales?
    /// The family that `styled(_:)` asks for, or `nil` for the fonts of the profile.
    public internal(set) var fontFamily: String?

    /// Gradients and patterns of `styled(_:)` by the place of their category.
    var fills: [Int: ChartFill] = [:]
    /// What `styled(_:)` was asked for.
    package internal(set) var host: ChartStyle?
    /// Whether `strokeWidthPoints` is that of the host.
    var ownsLineWidth = false

    /// The Swift-Style-Engine revision the evidence was drawn with, the lower bound in `Package.swift`.
    /// A host may resolve a newer version. The render key also holds the resolved colours and faces, so it
    /// changes with them.
    public static let styleRevision = "49967e698cadbf3d1be296498ec7e251eeb5e4ae"

    /// With the scales that belong to the profile. Those of the rounded profile have eight categories.
    public init(profile: DiagramProfile, context: Context) throws {
        try self.init(profile: profile, context: context, scales: profile == .rounded ? .rounded : .v1)
    }

    /// `scales` names the binding for quantities, missing values and help lines. With `nil`, help lines and notes have
    /// the label colour, and a chart that colours quantities or missing values is refused before it is drawn.
    public init(profile: DiagramProfile, context: Context, scales: ChartScaleProfile?) throws {
        try self.init(profile: profile, context: context, bindings: profile.styleBindings(), resolver: profile.resolver(), scales: scales?.binding())
    }

    /// The parts of a style one by one, so tests can leave some out.
    init(profile: DiagramProfile, context: Context, bindings map: StyleBindings, resolver: DTCGResolver, scales binding: ChartScaleBinding?) throws {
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
        self.scales = try binding?.scales(for: profile, context: context.modifiers)
        self.strokeWidthPoints = px * 72 / 96
        self.shape = try map.shape(in: tokens)
        // The scales made for the rounded profile carry more categories than its palette, in the same order.
        self.colors = scales?.binding.id == ChartScaleProfile.rounded.rawValue ? scales?.categories ?? resolved : resolved
    }

    public func categorical(count: Int) throws -> [ChartRGB] {
        guard (0...colors.count).contains(count) else {
            throw ChartThemeError.paletteOverflow(requested: count, available: colors.count)
        }
        return Array(colors.prefix(count))
    }

    /// The colour of one plan role. Unknown slots fail; nothing is repeated or invented.
    public func color(_ role: ColorRole) throws -> ChartRGB {
        func chosen() throws -> ChartScales {
            guard let scales else { throw ChartThemeError.unsupportedStyle(role: "\(role)") }
            return scales
        }
        return switch role {
        case .area: areaFill
        case .label: label
        case .stroke: stroke
        case .background: background
        case .muted: own?.guide ?? scales?.guideLine ?? label
        case .missing: try own?.missing ?? chosen().missing
        case .gathered: quiet(try color(.muted))
        case .categorical(let slot): try categorical(count: slot + 1)[slot]
        case .sequential(let t): try own.map { try Self.sample($0.sequential, at: t) } ?? chosen().sequential(at: t)
        case .diverging(let t): try own.map { try Self.sample($0.diverging, at: (t + 1) / 2) } ?? chosen().diverging(at: t)
        case .contrast(let fill):
            try weakest(label, on: fill) >= weakest(background, on: fill) ? label : background
        }
    }

    /// The palest step of a colour towards the background that a mark can have, with a contrast of 3.
    private func quiet(_ color: ChartRGB) -> ChartRGB {
        let steps = (0...20).map { Self.mix(color, into: background, Double($0) / 20) }
        return steps.first { Self.contrast($0, background) >= 3 } ?? color
    }

    /// The text colour of `ChartFinish.FillText.white` on a fill. The style decides it with `component.markLabel`:
    /// white from a contrast of 3 on in the rounded profile, otherwise the stronger of label and background colour.
    /// A theme from `styled(_:)` follows the same rule with its own two colours.
    public func white(on fill: ColorRole) throws -> ChartRGB {
        guard own != nil || !fills.isEmpty else { return try bindings.markLabelColor(on: color(fill), in: theme) }
        let white = ChartRGB(red: 1, green: 1, blue: 1)
        return try weakest(white, on: fill) >= 3 ? white : color(.contrast(on: fill))
    }

    /// The contrast of a text colour where a fill is closest to it.
    private func weakest(_ text: ChartRGB, on fill: ColorRole) throws -> Double {
        try ground(fill).map { Self.contrast(text, $0) }.min() ?? 1
    }

    /// The colour moved towards the label colour until it can be read as text on the background.
    public func readable(_ color: ChartRGB) -> ChartRGB {
        func mixed(_ t: Double) -> ChartRGB {
            ChartRGB(red: color.red + (label.red - color.red) * t, green: color.green + (label.green - color.green) * t, blue: color.blue + (label.blue - color.blue) * t)
        }
        let steps = (0...20).map { mixed(Double($0) / 20) }
        return steps.first { Self.contrast($0, background) >= 4.5 } ?? label
    }

    /// The colour at the upper end of a filled mark, or `nil` when it is flat. A colour that stands for a number always is,
    /// because another shade would be another value.
    public func gradientStart(_ role: ColorRole) throws -> ChartRGB? {
        switch role {
        case .area, .categorical, .gathered: try fill(role) != nil ? nil : shape.gradientStart(for: try color(role))
        default: nil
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
        var roles = plan.colorRoles.union([.area, .label, .stroke, .background])
        // Notes are written, and dots of a quantity are outlined, in the quiet colour.
        if !plan.notes.isEmpty || roles.contains(where: \.isQuantitative) { roles.insert(.muted) }
        for role in roles { out[role] = try color(role) }
        return out
    }

    /// Everything that decides the colours for quantities, as text for a render key.
    public var scaleIdentity: String {
        own.map { "\($0)" } ?? scales?.identity ?? "no chart scales"
    }

    /// The gradients and patterns, and a line width of the host, as text for a render key. Empty without any.
    public var fillIdentity: [String] {
        fills.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" } + (ownsLineWidth ? ["line=\(strokeWidthPoints)"] : [])
    }

    /// The theme path of a text role.
    public static func typographyPath(_ role: TextRole) -> TokenPath { TokenPath("component.\(role.rawValue).typography") }
}
