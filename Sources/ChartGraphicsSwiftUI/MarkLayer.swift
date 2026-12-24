// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import Charts
import SwiftUI

extension ColorRole {
    var isQuantitative: Bool {
        switch self {
        case .sequential, .diverging: true
        default: false
        }
    }
}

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

/// The native marks of one layer. Bounds are always explicit, so Swift Charts never stacks or interpolates.
/// Marks are told apart by their position in the layer, because a plan may use one identifier for several marks of an item.
struct MarkLayer: ChartContent {
    let scene: ChartScene
    let layer: Layer

    nonisolated init(scene: ChartScene, layer: Layer) {
        self.scene = scene
        self.layer = layer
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

    /// Swift Charts rounds bars by itself, so the plain style keeps that value.
    private var radius: CGFloat { scene.surface.isPlain ? 2 : scene.surface.radius }

    @ChartContentBuilder private func bars(_ bars: [Layer.Bar], _ horizontal: Bool) -> some ChartContent {
        let seams = StackSeams.overlaps(bars)
        ForEach(Array(bars.enumerated()), id: \.offset) { index, bar in
            let seam = seams[index]
            if seam != (0, 0) {
                self.stacked(bar, seam, horizontal)
            } else if horizontal {
                if let dodge = bar.dodge {
                    BarMark(xStart: .value("Start", bar.start), xEnd: .value("End", bar.end), y: .value("Category", bar.category), height: bar.width.dimension)
                        .position(by: .value("Group", dodge)).foregroundStyle(scene.fill(bar.paint)).cornerRadius(radius)
                } else {
                    BarMark(xStart: .value("Start", bar.start), xEnd: .value("End", bar.end), y: .value("Category", bar.category), height: bar.width.dimension)
                        .foregroundStyle(scene.fill(bar.paint)).cornerRadius(radius)
                }
            } else {
                if let dodge = bar.dodge {
                    BarMark(x: .value("Category", bar.category), yStart: .value("Start", bar.start), yEnd: .value("End", bar.end), width: bar.width.dimension)
                        .position(by: .value("Group", dodge)).foregroundStyle(scene.fill(bar.paint)).cornerRadius(radius)
                } else {
                    BarMark(x: .value("Category", bar.category), yStart: .value("Start", bar.start), yEnd: .value("End", bar.end), width: bar.width.dimension)
                        .foregroundStyle(scene.fill(bar.paint)).cornerRadius(radius)
                }
            }
        }
    }

    /// A piece of a stack that continues for one point under its neighbour.
    /// The offsets of Swift Charts belong to the edges on the screen, left and right or top and bottom, not to the first and second value.
    @ChartContentBuilder private func stacked(_ bar: Layer.Bar, _ seam: (start: Double, end: Double), _ horizontal: Bool) -> some ChartContent {
        let gap = scene.surface.gap / 2
        let (low, high) = scene.surface.gap > 0 ? (gap, -gap) : bar.start <= bar.end ? (seam.start, seam.end) : (seam.end, seam.start)
        if horizontal {
            BarMark(xStart: .value("Start", bar.start), xEnd: .value("End", bar.end), y: .value("Category", bar.category), height: bar.width.dimension)
                .offset(xStart: low, xEnd: high).foregroundStyle(scene.fill(bar.paint)).cornerRadius(radius)
        } else {
            // Values grow upwards, points downwards.
            BarMark(x: .value("Category", bar.category), yStart: .value("Start", bar.start), yEnd: .value("End", bar.end), width: bar.width.dimension)
                .offset(yStart: -high, yEnd: -low).foregroundStyle(scene.fill(bar.paint)).cornerRadius(radius)
        }
    }

    @ChartContentBuilder private func cells(_ cells: [Layer.Cell]) -> some ChartContent {
        ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
            let gap = scene.surface.gap / 2, w = gap > 0 && cell.width == .ratio(1) ? MarkDimension.inset(gap) : cell.width.dimension, h = gap > 0 && cell.height == .ratio(1) ? MarkDimension.inset(gap) : cell.height.dimension
            switch (cell.x, cell.y) {
            case (.category(let x), .category(let y)): RectangleMark(x: .value("x", x), y: .value("y", y), width: w, height: h).foregroundStyle(scene.fill(cell.paint)).cornerRadius(scene.surface.radius / 2)
            case (.category(let x), .number(let y)): RectangleMark(x: .value("x", x), y: .value("y", y), width: w, height: h).foregroundStyle(scene.fill(cell.paint)).cornerRadius(scene.surface.radius / 2)
            case (.number(let x), .category(let y)): RectangleMark(x: .value("x", x), y: .value("y", y), width: w, height: h).foregroundStyle(scene.fill(cell.paint)).cornerRadius(scene.surface.radius / 2)
            case (.number(let x), .number(let y)): RectangleMark(x: .value("x", x), y: .value("y", y), width: w, height: h).foregroundStyle(scene.fill(cell.paint)).cornerRadius(scene.surface.radius / 2)
            }
        }
    }

    @ChartContentBuilder private func blocks(_ blocks: [Layer.Block]) -> some ChartContent {
        ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
            RectangleMark(xStart: .value("x", block.x1), xEnd: .value("x", block.x2), yStart: .value("y", block.y1), yEnd: .value("y", block.y2))
                .foregroundStyle(scene.fill(block.paint)).cornerRadius(scene.surface.radius / 2)
        }
        // Background lines separate neighbours without changing any extent.
        ForEach(Array(blocks.filter(\.outlined).enumerated()), id: \.offset) { _, block in
            edges(block)
        }
    }

    @ChartContentBuilder private func edges(_ block: Layer.Block) -> some ChartContent {
        let style = scene.style(.hairline), color = scene.color(.background)
        RuleMark(x: .value("x", block.x1), yStart: .value("y", block.y1), yEnd: .value("y", block.y2)).lineStyle(style).foregroundStyle(color)
        RuleMark(x: .value("x", block.x2), yStart: .value("y", block.y1), yEnd: .value("y", block.y2)).lineStyle(style).foregroundStyle(color)
        RuleMark(xStart: .value("x", block.x1), xEnd: .value("x", block.x2), y: .value("y", block.y1)).lineStyle(style).foregroundStyle(color)
        RuleMark(xStart: .value("x", block.x1), xEnd: .value("x", block.x2), y: .value("y", block.y2)).lineStyle(style).foregroundStyle(color)
    }

    @ChartContentBuilder private func lines(_ lines: [Layer.Line]) -> some ChartContent {
        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
            ForEach(Array(line.points.enumerated()), id: \.offset) { _, p in
                LineMark(x: .value("x", p.x), y: .value("y", p.y), series: .value("Series", line.id))
            }
            .interpolationMethod(.linear)
            .lineStyle(scene.style(line.stroke))
            .foregroundStyle(scene.color(line.paint))
        }
    }

    @ChartContentBuilder private func areas(_ areas: [Layer.Area]) -> some ChartContent {
        ForEach(Array(areas.enumerated()), id: \.offset) { _, area in
            ForEach(Array(area.samples.enumerated()), id: \.offset) { _, s in
                AreaMark(x: .value("x", s.x), yStart: .value("Low", s.low), yEnd: .value("High", s.high), series: .value("Series", area.id))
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
            mark(point, grow: 0, scene.color(point.paint))
        }
    }

    @ChartContentBuilder private func mark(_ point: Layer.Point, grow: Double, _ color: SwiftUI.Color) -> some ChartContent {
        let side = 2 * (point.radius + grow), shape = SymbolShape(symbol: point.symbol), size = CGSize(width: side, height: side)
        switch (point.x, point.y) {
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
