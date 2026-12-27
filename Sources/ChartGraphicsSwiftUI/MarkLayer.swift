// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import Charts
import SwiftUI

extension Extent {
    var dimension: MarkDimension {
        switch self {
        // Full cells keep a hairline of background between them.
        case .ratio(1): .inset(0.5)
        case .ratio(let r): .ratio(r)
        case .points(let p): .fixed(p)
        case .inset(let i): .inset(i)
        }
    }
}

extension ChartContent {
    /// Corners of their own radius, for a bar that stands on its baseline.
    @ChartContentBuilder func corners(_ corners: BarCorners) -> some ChartContent {
        switch corners {
        case .all(let radius): self.corners(radius)
        case .some(let radii): cornerRadius(0).clipShape(UnevenRoundedRectangle(cornerRadii: radii, style: .continuous))
        }
    }
    /// `nil` keeps the corners that Swift Charts draws by itself.
    @ChartContentBuilder func corners(_ radius: Double?) -> some ChartContent {
        if let radius { cornerRadius(radius) } else { self }
    }
}

enum BarCorners { case all(Double?), some(RectangleCornerRadii) }

/// The native marks of one layer. Bounds are always explicit, so Swift Charts never stacks or interpolates.
/// Marks are told apart by their position in the layer, because a plan may use one identifier for several marks of an item.
struct MarkLayer: ChartContent {
    let scene: ChartScene
    let layer: Layer
    /// Points per axis unit, or per category.
    let unit: PlanPoint
    /// The names on the x axis. Lines, areas and their points count them from zero.
    let categories: [String]

    nonisolated init(scene: ChartScene, layer: Layer, unit: PlanPoint = PlanPoint(1, 1), categories: [String] = []) {
        self.scene = scene
        self.layer = layer
        self.unit = unit
        self.categories = categories
    }

    @ChartContentBuilder var body: some ChartContent {
        switch layer {
        case .bars(let bars, let horizontal): self.bars(bars, horizontal)
        case .cells(let cells): self.cells(cells)
        case .blocks(let blocks): self.blocks(blocks)
        case .lines(let lines): self.lines(lines)
        case .areas(let areas): self.areas(areas)
        case .points(let points): self.points(points)
        case .rules(let rules): self.rules(rules)
        // An empty Plot needs macOS 27 with the current SDK. No rules draw nothing either.
        case .sectors, .labels, .shapes, .arrows, .images: self.rules([])
        }
    }

    @ChartContentBuilder private func bars(_ bars: [Layer.Bar], _ horizontal: Bool) -> some ChartContent {
        let ends = self.ends(bars, horizontal), corners = self.corners(bars, horizontal)
        ForEach(Array(bars.enumerated()), id: \.offset) { index, bar in
            let end = ends[index], width = dimension(bar.width, band: horizontal ? unit.y : unit.x)
            if end != (0, 0) {
                self.stacked(bar, end, width, horizontal).corners(corners[index])
            } else if horizontal {
                if let dodge = bar.dodge {
                    BarMark(xStart: .value("Start", bar.start), xEnd: .value("End", bar.end), y: .value("Category", bar.category), height: width)
                        // Left to itself, Swift Charts draws the subgroups of horizontal bars over each other.
                        .position(by: .value("Group", dodge), axis: .vertical).foregroundStyle(scene.fill(bar.paint)).corners(corners[index])
                } else {
                    BarMark(xStart: .value("Start", bar.start), xEnd: .value("End", bar.end), y: .value("Category", bar.category), height: width)
                        .foregroundStyle(scene.fill(bar.paint)).corners(corners[index])
                }
            } else {
                if let dodge = bar.dodge {
                    BarMark(x: .value("Category", bar.category), yStart: .value("Start", bar.start), yEnd: .value("End", bar.end), width: width)
                        .position(by: .value("Group", dodge)).foregroundStyle(scene.fill(bar.paint)).corners(corners[index])
                } else {
                    BarMark(x: .value("Category", bar.category), yStart: .value("Start", bar.start), yEnd: .value("End", bar.end), width: width)
                        .foregroundStyle(scene.fill(bar.paint)).corners(corners[index])
                }
            }
        }
    }

    /// How far the start and the end of every bar move along the value axis, in points. With a gap both pieces
    /// draw back where they meet. Without one, a piece continues for one point under its neighbour.
    private func ends(_ bars: [Layer.Bar], _ horizontal: Bool) -> [(start: Double, end: Double)] {
        guard let marks = scene.marks, marks.gap > 0 else { return StackSeams.overlaps(bars) }
        return zip(bars, MarkGaps.touching(bars)).map { bar, touches in
            let inset = MarkGaps.inset(marks.gap, length: abs(bar.end - bar.start) * (horizontal ? unit.x : unit.y))
            let direction = bar.end > bar.start ? inset : -inset
            return (touches.start ? direction : 0, touches.end ? -direction : 0)
        }
    }

    private func corners(_ bars: [Layer.Bar], _ horizontal: Bool) -> [BarCorners] {
        guard let marks = scene.marks else { return bars.map { _ in .all(nil) } }
        let groups = Double(max(1, Set(bars.compactMap(\.dodge)).count))
        let (band, length) = horizontal ? (unit.y, unit.x) : (unit.x, unit.y)
        let radii = bars.map { marks.corner(points($0.width, band: band) / ($0.dodge == nil ? 1 : groups), abs($0.end - $0.start) * length) }
        guard scene.options.finish.refinesMarks else { return radii.map { .all($0) } }
        // A bar is square on its baseline and where another piece of the stack goes on. Only its free end is round.
        return zip(zip(bars, radii), MarkGaps.touching(bars)).map { pair, touches in
            let (bar, radius) = pair, upwards = bar.end >= bar.start
            let start = bar.start == 0 || bar.standsOnStart == true || touches.start ? 0 : radius, end = touches.end ? 0 : radius
            let (low, high) = upwards ? (start, end) : (end, start)
            return .some(horizontal ? RectangleCornerRadii(topLeading: low, bottomLeading: low, bottomTrailing: high, topTrailing: high)
                : RectangleCornerRadii(topLeading: high, bottomLeading: low, bottomTrailing: low, topTrailing: high))
        }
    }

    /// The offsets of Swift Charts belong to the edges on the screen, left and right or top and bottom, not to the first and second value.
    @ChartContentBuilder private func stacked(_ bar: Layer.Bar, _ end: (start: Double, end: Double), _ width: MarkDimension, _ horizontal: Bool) -> some ChartContent {
        let (low, high) = bar.start <= bar.end ? (end.start, end.end) : (end.end, end.start)
        if horizontal {
            BarMark(xStart: .value("Start", bar.start), xEnd: .value("End", bar.end), y: .value("Category", bar.category), height: width)
                .offset(xStart: low, xEnd: high).foregroundStyle(scene.fill(bar.paint))
        } else {
            // Values grow upwards, points downwards.
            BarMark(x: .value("Category", bar.category), yStart: .value("Start", bar.start), yEnd: .value("End", bar.end), width: width)
                .offset(yStart: -high, yEnd: -low).foregroundStyle(scene.fill(bar.paint))
        }
    }

    /// Full cells and bars leave the gap of the style between them.
    private func dimension(_ extent: Extent, band: Double) -> MarkDimension {
        guard extent == .ratio(1), let gap = scene.marks?.gap, gap > 0 else { return extent.dimension }
        return .inset(MarkGaps.inset(gap, length: band))
    }

    private func points(_ extent: Extent, band: Double) -> Double {
        switch extent {
        case .ratio(let r): r * band
        case .points(let p): p
        case .inset(let i): band - 2 * i
        }
    }

    @ChartContentBuilder private func cells(_ cells: [Layer.Cell]) -> some ChartContent {
        ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
            let w = dimension(cell.width, band: unit.x), h = dimension(cell.height, band: unit.y), fill = scene.fill(cell.paint)
            let corner = scene.marks?.corner(points(cell.width, band: unit.x), points(cell.height, band: unit.y), tiled: true)
            switch (cell.x, cell.y) {
            case (.category(let x), .category(let y)): RectangleMark(x: .value("x", x), y: .value("y", y), width: w, height: h).foregroundStyle(fill).corners(corner)
            case (.category(let x), .number(let y)): RectangleMark(x: .value("x", x), y: .value("y", y), width: w, height: h).foregroundStyle(fill).corners(corner)
            case (.number(let x), .category(let y)): RectangleMark(x: .value("x", x), y: .value("y", y), width: w, height: h).foregroundStyle(fill).corners(corner)
            case (.number(let x), .number(let y)): RectangleMark(x: .value("x", x), y: .value("y", y), width: w, height: h).foregroundStyle(fill).corners(corner)
            }
        }
    }

    @ChartContentBuilder private func blocks(_ blocks: [Layer.Block]) -> some ChartContent {
        if let marks = scene.marks {
            let sides = MarkGaps.touching(blocks)
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                self.block(block, sides[index], marks)
            }
        } else {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                RectangleMark(xStart: .value("x", block.x1), xEnd: .value("x", block.x2), yStart: .value("y", block.y1), yEnd: .value("y", block.y2))
                    .foregroundStyle(scene.fill(block.paint))
            }
            // Background lines separate neighbours without changing any extent.
            ForEach(Array(blocks.filter(\.outlined).enumerated()), id: \.offset) { _, block in
                edges(block)
            }
        }
    }

    /// A block without an outline belongs to a continuous surface and has neither gaps nor corners.
    @ChartContentBuilder private func block(_ block: Layer.Block, _ sides: MarkGaps.Sides, _ marks: MarkShape) -> some ChartContent {
        let width = abs(block.x2 - block.x1) * unit.x, height = abs(block.y2 - block.y1) * unit.y
        let x = MarkGaps.inset(marks.gap, length: width), y = MarkGaps.inset(marks.gap, length: height)
        let mark = RectangleMark(xStart: .value("x", min(block.x1, block.x2)), xEnd: .value("x", max(block.x1, block.x2)),
                                 yStart: .value("y", min(block.y1, block.y2)), yEnd: .value("y", max(block.y1, block.y2)))
        if block.outlined {
            // As for bars, the offsets go left to right and top to bottom.
            mark.offset(xStart: sides.x1 ? x : 0, xEnd: sides.x2 ? -x : 0, yStart: sides.y2 ? y : 0, yEnd: sides.y1 ? -y : 0)
                .foregroundStyle(scene.fill(block.paint)).corners(marks.corner(width, height, tiled: true))
        } else if scene.options.finish.refinesMarks, block.paint.opacity == 1 {
            // A surface has one flat colour for one value. Half a point under the next block closes the seam between them.
            mark.offset(xStart: 0, xEnd: sides.x2 ? 0.5 : 0, yStart: 0, yEnd: sides.y1 ? 0.5 : 0).foregroundStyle(scene.swatch(block.paint))
        } else {
            mark.foregroundStyle(scene.fill(block.paint))
        }
    }

    @ChartContentBuilder private func edges(_ block: Layer.Block) -> some ChartContent {
        let style = scene.style(.hairline), color = scene.color(.background)
        RuleMark(x: .value("x", block.x1), yStart: .value("y", block.y1), yEnd: .value("y", block.y2)).lineStyle(style).foregroundStyle(color)
        RuleMark(x: .value("x", block.x2), yStart: .value("y", block.y1), yEnd: .value("y", block.y2)).lineStyle(style).foregroundStyle(color)
        RuleMark(xStart: .value("x", block.x1), xEnd: .value("x", block.x2), y: .value("y", block.y1)).lineStyle(style).foregroundStyle(color)
        RuleMark(xStart: .value("x", block.x1), xEnd: .value("x", block.x2), y: .value("y", block.y2)).lineStyle(style).foregroundStyle(color)
    }

    /// Round ends go with round corners. They would close the gaps of a dashed line.
    private func style(_ stroke: ChartGraphicsCore.Stroke) -> StrokeStyle {
        var style = scene.style(stroke)
        if scene.marks != nil, style.dash.isEmpty { style.lineCap = .round }
        return style
    }

    private func name(_ place: Double) -> String? {
        categories.isEmpty ? nil : categories[min(categories.count - 1, max(0, Int(place.rounded())))]
    }
    private func onAxis(_ x: PlanValue) -> PlanValue { if case .number(let place) = x, let name = name(place) { .category(name) } else { x } }

    @ChartContentBuilder private func lines(_ lines: [Layer.Line]) -> some ChartContent {
        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
            ForEach(Array(line.points.enumerated()), id: \.offset) { _, p in
                if let name = name(p.x) {
                    LineMark(x: .value("x", name), y: .value("y", p.y), series: .value("Series", line.id))
                } else {
                    LineMark(x: .value("x", p.x), y: .value("y", p.y), series: .value("Series", line.id))
                }
            }
            .interpolationMethod(.linear)
            .lineStyle(style(line.stroke))
            .foregroundStyle(scene.color(line.paint))
        }
    }

    @ChartContentBuilder private func areas(_ areas: [Layer.Area]) -> some ChartContent {
        ForEach(Array(areas.enumerated()), id: \.offset) { _, area in
            ForEach(Array(area.samples.enumerated()), id: \.offset) { _, s in
                if let name = name(s.x) {
                    AreaMark(x: .value("x", name), yStart: .value("Low", s.low), yEnd: .value("High", s.high), series: .value("Series", area.id))
                } else {
                    AreaMark(x: .value("x", s.x), yStart: .value("Low", s.low), yEnd: .value("High", s.high), series: .value("Series", area.id))
                }
            }
            .interpolationMethod(.linear)
            .foregroundStyle(scene.fill(area.paint))
        }
    }

    @ChartContentBuilder private func points(_ points: [Layer.Point]) -> some ChartContent {
        ForEach(Array(points.enumerated()), id: \.offset) { _, point in
            if point.outlined { mark(point, grow: point.paint.role.isQuantitative ? 2 : 1, scene.color(.background)) }
            // The middle of a diverging scale is almost the colour of a light page, its ends that of a dark one.
            if point.paint.role.isQuantitative { mark(point, grow: 1, scene.color(.muted)) }
            // A circle that the legend shows as a filled swatch takes the pattern of its series too.
            if point.key != nil { mark(point, grow: 0, scene.swatch(point.paint)) } else { mark(point, grow: 0, scene.color(point.paint)) }
        }
    }

    @ChartContentBuilder private func mark(_ point: Layer.Point, grow: Double, _ color: some ShapeStyle) -> some ChartContent {
        let side = 2 * (point.radius + grow), shape = SymbolShape(symbol: point.symbol), size = CGSize(width: side, height: side)
        switch (onAxis(point.x), point.y) {
        case (.category(let x), .category(let y)): PointMark(x: .value("x", x), y: .value("y", y)).symbol(shape).symbolSize(size).foregroundStyle(color)
        case (.category(let x), .number(let y)): PointMark(x: .value("x", x), y: .value("y", y)).symbol(shape).symbolSize(size).foregroundStyle(color)
        case (.number(let x), .category(let y)): PointMark(x: .value("x", x), y: .value("y", y)).symbol(shape).symbolSize(size).foregroundStyle(color)
        case (.number(let x), .number(let y)): PointMark(x: .value("x", x), y: .value("y", y)).symbol(shape).symbolSize(size).foregroundStyle(color)
        }
    }

    @ChartContentBuilder private func rules(_ rules: [Layer.Rule]) -> some ChartContent {
        ForEach(Array(rules.enumerated()), id: \.offset) { _, rule in
            self.rule(rule).lineStyle(scene.style(rule.stroke)).foregroundStyle(scene.color(rule.paint))
        }
    }

    @ChartContentBuilder private func rule(_ rule: Layer.Rule) -> some ChartContent {
        switch (rule.direction, rule.at) {
        case (.horizontal, .number(let y)):
            if let a = rule.from, let b = rule.to { RuleMark(xStart: .value("x", a), xEnd: .value("x", b), y: .value("y", y)) } else { RuleMark(y: .value("y", y)) }
        case (.horizontal, .category(let y)):
            if let a = rule.from, let b = rule.to { RuleMark(xStart: .value("x", a), xEnd: .value("x", b), y: .value("y", y)) } else { RuleMark(y: .value("y", y)) }
        case (.vertical, .number(let x)):
            if let a = rule.from, let b = rule.to { RuleMark(x: .value("x", x), yStart: .value("y", a), yEnd: .value("y", b)) } else { RuleMark(x: .value("x", x)) }
        case (.vertical, .category(let x)):
            if let a = rule.from, let b = rule.to { RuleMark(x: .value("x", x), yStart: .value("y", a), yEnd: .value("y", b)) } else { RuleMark(x: .value("x", x)) }
        }
    }
}

/// Symbols that stay distinguishable without colour. All fill the same square.
struct SymbolShape: ChartSymbolShape {
    let symbol: PlanSymbol
    var perceptualUnitRect: CGRect { CGRect(x: 0, y: 0, width: 1, height: 1) }

    func path(in r: CGRect) -> Path {
        let w = min(r.width, r.height)
        func polygon(_ points: [(Double, Double)]) -> Path {
            Path { path in
                path.addLines(points.map { CGPoint(x: r.minX + $0.0 * r.width, y: r.minY + $0.1 * r.height) })
                path.closeSubpath()
            }
        }
        let plus: [(Double, Double)] = [(0.36, 0), (0.64, 0), (0.64, 0.36), (1, 0.36), (1, 0.64), (0.64, 0.64), (0.64, 1), (0.36, 1), (0.36, 0.64), (0, 0.64), (0, 0.36), (0.36, 0.36)]
        switch symbol {
        case .circle: return Path(ellipseIn: r)
        case .square: return Path(r.insetBy(dx: r.width * 0.06, dy: r.height * 0.06))
        case .triangle: return polygon([(0.5, 0), (1, 1), (0, 1)])
        case .triangleDown: return polygon([(0, 0), (1, 0), (0.5, 1)])
        case .diamond: return polygon([(0.5, 0), (1, 0.5), (0.5, 1), (0, 0.5)])
        case .plus: return polygon(plus)
        case .cross:
            let turn = CGAffineTransform(translationX: r.midX, y: r.midY).rotated(by: .pi / 4).translatedBy(x: -r.midX, y: -r.midY)
            return polygon(plus).applying(turn)
        case .ring:
            let line = max(1, w * 0.22)
            return Path(ellipseIn: r.insetBy(dx: line / 2, dy: line / 2)).strokedPath(StrokeStyle(lineWidth: line))
        }
    }
}
