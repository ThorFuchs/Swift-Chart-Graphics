// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ColorKit
import DesignTokensCore
import Foundation
import Paint

/// How the marks of a category are filled, on top of their colour. Marks whose colour stands for a number are always plain,
/// because a gradient or a pattern would read as another value. Lines, points and text take the colour alone.
public enum ChartFill: Hashable, Sendable {
    public struct Stop: Hashable, Sendable {
        /// From 0 at the start to 1 at the end.
        public var offset: Double
        public var color: ChartRGB
        public init(offset: Double, color: ChartRGB) { (self.offset, self.color) = (offset, color) }
    }

    /// The colour, with the light gradient of the style if it has one.
    case plain
    /// `angle` in degrees, clockwise: 0 runs from left to right and 90 from top to bottom.
    case gradient(angle: Double = 90, stops: [Stop])
    /// A tile of Swift-Color by its key, such as `stripes.diagonal`, drawn in the colour of the category. `background` lies
    /// between the shapes, by default a quiet tone of the same colour. `size` is the width of one tile in points. A key that
    /// Swift-Color does not have leaves the colour alone.
    case pattern(String, background: ChartRGB? = nil, size: Double? = nil)
}

/// A fill with everything resolved, ready to draw.
public enum ResolvedFill: Hashable, Sendable {
    /// `start` and `end` lie in the unit square of the mark, with y downwards.
    case gradient(stops: [ChartFill.Stop], start: PlanPoint, end: PlanPoint)
    case tile(ChartTile)
}

/// One repetition of a pattern.
public struct ChartTile: Hashable, Sendable {
    public struct Shape: Hashable, Sendable {
        /// In the unit square of the tile, with y downwards. A shape may reach into the next tile.
        public let outline: TilePrimitive
        public let color: ChartRGB
    }
    /// In points.
    public let width: Double, height: Double
    public let background: ChartRGB
    public let shapes: [Shape]
}

/// The corners and gaps of a style in points.
package struct MarkShape {
    package let radius: Double, gap: Double

    package init?(_ shape: DiagramShape) {
        guard shape != .plain else { return nil }
        (radius, gap) = (shape.markRadius * 72 / 96, shape.markGap * 72 / 96)
    }
    /// Cells and blocks lie close together and get half of the radius. A small mark gets less.
    package func corner(_ width: Double, _ height: Double, tiled: Bool = false) -> Double {
        max(0, min(tiled ? radius / 2 : radius, width / 2, height / 2))
    }
}

extension ChartTheme {
    private static let tiles = Result { try TileCatalog.bundled() }
    /// The height of the tiles that are not square, for a width of 1. Swift-Color 0.2 gives the width only.
    private static let heights: [String: Double] = [
        "tessellation.hexagon": 1 / 3.0.squareRoot(), "tessellation.triangle": 3.0.squareRoot(), "tessellation.rhombus": 1 / 3.0.squareRoot(),
        "tessellation.hexagonTriangle": 3.0.squareRoot(), "tessellation.dodecagonTriangle": 1 / 3.0.squareRoot(),
        "frieze.stepMeander": 0.6, "frieze.braided": 0.6, "frieze.palmette": 0.75, "frieze.waveFrieze": 0.75,
    ]

    /// The gradient or pattern of a role, or `nil` for a plain colour. Only categories and single series have one.
    public func fill(_ role: ColorRole) throws -> ResolvedFill? {
        let slot: Int
        switch role {
        case .area: slot = 0
        case .categorical(let index): slot = index
        default: return nil
        }
        switch fills[slot] {
        case nil, .plain: return nil
        case .gradient(let angle, let stops)?:
            guard stops.count > 1, angle.isFinite else { return nil }
            // From edge to edge of the square, so that both ends can be seen at every angle.
            let x = cos(angle * .pi / 180), y = sin(angle * .pi / 180), reach = 0.5 / max(abs(x), abs(y))
            return .gradient(stops: stops, start: PlanPoint(0.5 - x * reach, 0.5 - y * reach), end: PlanPoint(0.5 + x * reach, 0.5 + y * reach))
        case .pattern(let name, let ground, let size)?:
            guard let pattern = try? Self.tiles.get().pattern(name) else { return nil }
            let base = try color(role), quiet = ground ?? Self.mix(base, into: background, 0.3)
            let width = size ?? pattern.previewCellPoints * 0.5
            guard width.isFinite, width >= 1 else { return nil }
            let shapes = pattern.operations.map { operation in
                let color = switch operation.channel {
                case .background: quiet
                case .primary: base
                case .secondary: Self.mix(base, into: quiet, 0.65)
                case .tertiary: Self.mix(base, into: quiet, 0.35)
                }
                return ChartTile.Shape(outline: operation.primitive, color: color)
            }
            return .tile(ChartTile(width: width, height: width * (Self.heights[pattern.key] ?? 1), background: quiet, shapes: shapes))
        }
    }

    /// Whether text on this fill needs a plate in the background colour of the pattern, because it would be lost between the shapes.
    public func isPatterned(_ role: ColorRole) -> Bool {
        if case .tile? = try? fill(role) { true } else { false }
    }

    /// The colours that lie under a text on this fill.
    func ground(_ role: ColorRole) throws -> [ChartRGB] {
        switch try fill(role) {
        case .gradient(let stops, _, _)?: stops.map(\.color)
        case .tile(let tile)?: [tile.background]
        case nil: [try color(role)]
        }
    }

    /// The fills of `style` at the places where its colours went, and its shape of marks.
    mutating func take(_ style: ChartStyle) {
        host = style
        for (index, fill) in style.fills.enumerated() where fill != .plain {
            if style.palette.isEmpty {
                fills[index] = fill
            } else if style.palette.indices.contains(index), let slot = colors.firstIndex(of: style.palette[index]) {
                fills[slot] = fill
            }
        }
        let pixels = 96.0 / 72
        shape = DiagramShape(markRadius: style.radius.map { $0 * pixels } ?? shape.markRadius, markGap: style.gap.map { $0 * pixels } ?? shape.markGap,
                             markGradient: style.lift ?? shape.markGradient, node: shape.node)
        if let width = style.lineWidth { (strokeWidthPoints, ownsLineWidth) = (width, true) }
    }
}
