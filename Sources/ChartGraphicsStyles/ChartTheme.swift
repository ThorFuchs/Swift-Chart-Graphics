// SPDX-License-Identifier: Apache-2.0
import ColorKit
import DesignTokensCore

public enum ChartThemeError: Error, Equatable, Sendable {
    case invalidRole(String)
    case incompletePalette
    case paletteOverflow(requested: Int, available: Int)
    case unverifiedFace(String)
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
    public let background: RGBColor
    public let label: RGBColor
    public let stroke: RGBColor
    public let areaFill: RGBColor
    public let strokeWidthPoints: Double
    private let colors: [RGBColor]

    public init(profile: DiagramProfile, context: Context) throws {
        let map = try profile.styleBindings()
        let tokens = try profile.resolver().resolveStrict(context: context.modifiers)
        func color(_ role: String) throws -> RGBColor {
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
        self.strokeWidthPoints = px * 72 / 96
        self.colors = resolved
    }

    public func categorical(count: Int) throws -> [RGBColor] {
        guard (0...colors.count).contains(count) else {
            throw ChartThemeError.paletteOverflow(requested: count, available: colors.count)
        }
        return Array(colors.prefix(count))
    }
}
