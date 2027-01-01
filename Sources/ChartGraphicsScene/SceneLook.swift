// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import DiagramKit

/// The measures of columns that are not in the style.
///
/// In the refined finish of the rounded profile they are those of Swift Charts without any modifier, read from the vectors that it
/// draws on macOS 27. Values that a host sets in its ``ChartStyle`` win. Everything else keeps the measures of the style.
struct SceneLook {
    /// The size of axis labels and legend labels in the rounded profile, in points.
    static let textSize = 11.0
    /// Every bar of a group leaves this part of its share to the gaps, as a single column does in its category.
    static let groupShare = 0.7

    /// Hairlines behind the marks, a legend of dots below the plot and the numbers of the y axis on the right.
    let isNative: Bool
    /// In points.
    let radius: Double?
    /// Between the pieces of a stack, in points.
    let gap: Double
    /// The corners and gaps of everything that is not a bar, as the style has them.
    let tiles: MarkShape?
    /// Whether the corners bend like those of Apple's own shapes, or are parts of a circle.
    var isContinuous: Bool { isNative }
    let line: (role: ColorRole, opacity: Double, width: Double)
    /// Between the plot and the labels of its axes.
    let beside: Double, below: Double

    init(_ theme: ChartTheme, _ finish: ChartFinish) {
        isNative = finish.refinesMarks && theme.profile == .rounded
        radius = isNative ? theme.host?.radius ?? 2 : MarkShape(theme.shape)?.radius
        gap = isNative ? theme.host?.gap ?? 0 : MarkShape(theme.shape)?.gap ?? 0
        tiles = MarkShape(theme.shape)
        line = !isNative ? (.stroke, 1, 0.75) : theme.host?.stroke != nil ? (.stroke, 1, 0.5) : (.label, 0.26, 0.5)
        (beside, below) = isNative ? (4, 4) : (6, finish.refinesMarks ? 7 : 4)
    }

    /// A box with the corners of `radii`, as far as they fit.
    func outline(_ box: PlanRect, _ radii: SceneOutline.Corners) -> SceneOutline {
        guard isContinuous, radii != .init(0) else { return .rect(.init(box), corners: radii) }
        let most = min(box.width, box.height) / 2 / Self.corner[0].y
        func bend(_ x: Double, _ y: Double, _ radius: Double, from: (Double, Double), to: (Double, Double)) -> [SceneOutline.Command] {
            let r = min(radius, most)
            guard r > 0 else { return [.line(.init(x: x, y: y))] }
            let p = Self.corner.map { ScenePoint(x: x + r * (from.0 * $0.y + to.0 * $0.x), y: y + r * (from.1 * $0.y + to.1 * $0.x)) }
            return [.line(p[0])] + stride(from: 1, to: p.count, by: 3).map { .curve(p[$0], p[$0 + 1], to: p[$0 + 2]) }
        }
        var path = bend(box.x, box.y, radii.topLeft, from: (0, 1), to: (1, 0)) + bend(box.maxX, box.y, radii.topRight, from: (-1, 0), to: (0, 1))
            + bend(box.maxX, box.maxY, radii.bottomRight, from: (0, -1), to: (-1, 0)) + bend(box.x, box.maxY, radii.bottomLeft, from: (1, 0), to: (0, -1))
        if case .line(let first) = path[0] { path[0] = .move(first) }
        return .path(path + [.close])
    }

    /// Three curves around a corner of radius 1 at the origin, from the side below it to the side on its right.
    private static let corner: [(x: Double, y: Double)] = [
        (0, 1.528665), (0, 1.08849), (0, 0.86841), (0.07491, 0.63149), (0.16906, 0.37282), (0.37282, 0.16906), (0.63149, 0.07491), (0.86841, 0), (1.08849, 0), (1.528665, 0),
    ]
}
