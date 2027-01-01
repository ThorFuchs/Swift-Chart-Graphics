// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A line across the plot at one value, such as a mean or a target.
public struct ValueLine: Hashable, Sendable, Codable {
    /// The place on the value axis.
    public var value: Double
    public var text: String
    /// The values run to the right, so the line stands upright.
    public var horizontal: Bool
}

/// Where the lines at a value lie, in points.
public enum ValueLineLayout {
    public struct Drawing: Hashable, Sendable {
        public let line: ValueLine
        /// The pieces of the line. It stops at numbers, so that it does not strike them through.
        public let pieces: [LabelLayout.Segment]
        public let label: PlanRect
    }
    /// Of the line, in points.
    public static let width = 1.5, dash = [5.0, 3.0]
    static let gap = 2.0

    public static func drawings(_ finished: FinishedPanel, in t: PlotTransform, measure: ChartPlan.Measure) -> [Drawing] {
        guard let lines = finished.panel.valueLines, let horizontal = lines.first?.horizontal else { return [] }
        let frame = t.frame, marks = marks(finished.panel, t, horizontal: horizontal)
        var taken = numbers(finished, t, measure: measure)
        for arrow in ChangeLayout.drawings(finished, in: t, measure: measure) {
            taken.append(arrow.badge)
            taken += zip(arrow.line, arrow.line.dropFirst()).flatMap(boxes)
        }
        let places = lines.map { horizontal ? t.x(.number($0.value)) : t.y(.number($0.value)) }
        // A name keeps clear of the other lines too.
        func strip(_ v: Double) -> PlanRect {
            horizontal ? PlanRect(x: v - 1, y: frame.y, width: 2, height: frame.height) : PlanRect(x: frame.x, y: v - 1, width: frame.width, height: 2)
        }
        var labels: [PlanRect] = []
        for (i, line) in lines.enumerated() {
            guard let v = places[i] else { labels.append(PlanRect(x: 0, y: 0, width: 0, height: 0)); continue }
            let size = measure(line.text, .axisLabel), others = places.enumerated().compactMap { $0 == i ? nil : $1 }.map(strip)
            let free = horizontal ? frame.height - size.height : frame.width - size.width
            var best: (cost: Double, box: PlanRect)?
            for step in 0...32 {
                // From the end of the line to its start, first on the far side of the marks.
                let share = Double(step) / 32
                for far in [true, false] {
                    let box = horizontal
                        ? PlanRect(x: far ? v + gap + 2 : v - gap - 2 - size.width, y: frame.y + max(0, free) * share, width: size.width, height: size.height)
                        : PlanRect(x: frame.maxX - size.width - max(0, free) * share, y: far ? v - gap - size.height : v + gap, width: size.width, height: size.height)
                    var cost = share * 0.1 + (far ? 0 : 0.02)
                    // The ground under a name would cut a notch into a mark right beside it.
                    let ground = PlanRect(x: box.x - 4, y: box.y, width: box.width + 8, height: box.height)
                    cost += overlap(box, taken + others) * 20 + overlap(ground, marks) * 10
                    cost += (1 - overlap(box, [frame.grown(2)])) * 40
                    if cost < best?.cost ?? .infinity { best = (cost, box) }
                }
            }
            labels.append(best?.box ?? strip(v))
            taken.append(labels[i].grown(1))
        }
        return lines.indices.compactMap { i in
            guard let v = places[i] else { return nil }
            // Everything that the line would strike through, in the order along it.
            let stops = taken.filter { horizontal ? $0.x - 1 < v && $0.maxX + 1 > v : $0.y - 1 < v && $0.maxY + 1 > v }
                .filter { min($0.width, $0.height) > 4 }.map { horizontal ? ($0.y - 3, $0.maxY + 3) : ($0.x - 3, $0.maxX + 3) }.sorted { $0.0 < $1.0 }
            var at = horizontal ? frame.y : frame.x, pieces: [LabelLayout.Segment] = []
            let end = horizontal ? frame.maxY : frame.maxX
            for stop in stops + [(end, end)] {
                if stop.0 - at > 1 {
                    let to = min(stop.0, end)
                    pieces.append(horizontal ? .init(PlanPoint(v, at), PlanPoint(v, to)) : .init(PlanPoint(at, v), PlanPoint(to, v)))
                }
                at = max(at, stop.1)
            }
            return Drawing(line: lines[i], pieces: pieces, label: labels[i])
        }
    }

    /// The part of a box that others cover, counted once for each.
    static func overlap(_ box: PlanRect, _ others: [PlanRect]) -> Double {
        let area = max(1, box.width * box.height)
        return others.reduce(0) { sum, other in
            let w = min(box.maxX, other.maxX) - max(box.x, other.x), h = min(box.maxY, other.maxY) - max(box.y, other.y)
            return w > 0 && h > 0 ? sum + w * h / area : sum
        }
    }

    /// A slanted line as small boxes.
    private static func boxes(_ a: PlanPoint, _ b: PlanPoint) -> [PlanRect] {
        let count = max(1, Int(min(200, hypot(b.x - a.x, b.y - a.y) / 4)))
        return (0...count).map { i in
            let share = Double(i) / Double(count)
            return PlanRect(x: a.x + (b.x - a.x) * share - 2, y: a.y + (b.y - a.y) * share - 2, width: 4, height: 4)
        }
    }

    static func marks(_ panel: Panel, _ t: PlotTransform, horizontal: Bool) -> [PlanRect] {
        func box(_ a: PlanPoint, _ b: PlanPoint) -> PlanRect { PlanRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)) }
        return panel.layers.flatMap { layer -> [PlanRect] in
            switch layer {
            case .bars(let bars, _):
                return bars.compactMap { bar in
                    guard let span = panel.span(of: bar, in: t, horizontal: horizontal) else { return nil }
                    guard let a = horizontal ? t.x(.number(bar.start)) : t.y(.number(bar.start)), let b = horizontal ? t.x(.number(bar.end)) : t.y(.number(bar.end)) else { return nil }
                    return horizontal ? box(PlanPoint(a, span.from), PlanPoint(b, span.to)) : box(PlanPoint(span.from, a), PlanPoint(span.to, b))
                }
            case .blocks(let blocks):
                return blocks.compactMap { block in
                    guard let a = t.point(PlanPoint(block.x1, block.y1)), let b = t.point(PlanPoint(block.x2, block.y2)) else { return nil }
                    return box(a, b)
                }
            case .lines(let lines):
                return lines.flatMap { line in
                    let points = line.points.compactMap { t.point($0) }
                    return zip(points, points.dropFirst()).flatMap(boxes)
                }
            default: return []
            }
        }
    }

    /// The numbers and names that are already in the plot.
    static func numbers(_ finished: FinishedPanel, _ t: PlotTransform, measure: ChartPlan.Measure) -> [PlanRect] {
        func box(_ p: PlanPoint, _ size: (width: Double, height: Double), dx: Double, dy: Double) -> PlanRect {
            PlanRect(x: p.x + dx - size.width / 2, y: p.y + dy - size.height / 2, width: size.width, height: size.height)
        }
        var out: [PlanRect] = []
        for case .labels(let labels) in finished.panel.layers {
            for label in labels {
                guard let p = t.point(label.x, label.y) else { continue }
                let size = measure(label.text, label.role)
                // Too large for its mark, so it is not drawn.
                if let fit = label.fit, size.width > fit.x * t.unit.x || size.height > fit.y * t.unit.y { continue }
                let x = label.distance + size.width / 2, y = label.distance + size.height / 2
                switch label.anchor {
                case .center: out.append(box(p, size, dx: 0, dy: 0))
                case .above: out.append(box(p, size, dx: 0, dy: -y))
                case .below: out.append(box(p, size, dx: 0, dy: y))
                case .leading: out.append(box(p, size, dx: -x, dy: 0))
                case .trailing: out.append(box(p, size, dx: x, dy: 0))
                }
            }
        }
        for end in finished.values + finished.names {
            guard let p = t.point(end.x, end.y) else { continue }
            let size = measure(end.text, .axisLabel), away = finished.markRadius + ChartPlan.endGap, across = finished.markRadius + ChartPlan.endGap / 2
            // Subgroups of a category stand beside its middle.
            let vertical = end.side == .leading || end.side == .trailing, shift = (vertical ? t.unit.y : t.unit.x) * end.shift
            switch end.side {
            case .leading: out.append(box(p, size, dx: -away - size.width / 2, dy: shift))
            case .trailing: out.append(box(p, size, dx: away + size.width / 2, dy: shift))
            case .above: out.append(box(p, size, dx: shift, dy: -across - size.height / 2))
            case .below: out.append(box(p, size, dx: shift, dy: across + size.height / 2))
            case .center:
                let isLevel = if case .category = finished.panel.y.scale { true } else { false }
                out.append(box(p, size, dx: isLevel ? 0 : t.unit.x * end.shift, dy: isLevel ? t.unit.y * end.shift : 0))
            }
        }
        return out
    }
}

extension Panel {
    /// Lengthens the value axis so that every line lies on it.
    mutating func includeValueLines(_ format: ChartNumberFormat) {
        guard let lines = valueLines, let horizontal = lines.first?.horizontal else { return }
        var axis = horizontal ? x : y
        guard case .number(let low, let high) = axis.scale else { return }
        let least = lines.map(\.value).min() ?? low, most = lines.map(\.value).max() ?? high
        guard least < low || most > high else { return }
        let nice = Ticks.nice(min(low, least), max(high, most), format: format)
        (axis.scale, axis.ticks) = (.number(lower: least < low ? nice.lower : low, upper: most > high ? nice.upper : high), nice.ticks.filter { $0.value >= min(low, nice.lower) })
        if horizontal { x = axis } else { y = axis }
    }
}

extension FinishedPanel {
    /// The number above the highest column of a waterfall needs a line of text below the end of the axis, or it would be left out.
    mutating func makeRoomAboveColumns(height: Double, measure: ChartPlan.Measure) {
        guard height > 0, case .number(let low, let high) = panel.y.scale, high > low else { return }
        let line = measure("0", .axisLabel).height, rows = (panel.y.hidden || panel.y.title.isEmpty ? 0 : line) + (panel.x.hidden || panel.x.title.isEmpty ? 0 : line) + (caption == nil ? 0 : line + 4)
        let length = max(1, height - rows - 3 * line)
        var upper = high
        for case .labels(let labels) in panel.layers {
            for label in labels where label.anchor == .above {
                guard case .number(let value) = label.y else { continue }
                let room = measure(label.text, label.role).height + label.distance + 1
                upper = max(upper, low + (value - low) * length / max(length / 3, length - room))
            }
        }
        if upper > high { panel.y.scale = .number(lower: low, upper: upper) }
    }

    /// A finish may shorten the axis to the marks. Every line and its name still need a place.
    mutating func makeRoomForValueLines(width: Double, height: Double, beside: Double, measure: ChartPlan.Measure) {
        guard let lines = panel.valueLines, let horizontal = lines.first?.horizontal, case .number(let low, let high) = (horizontal ? panel.x : panel.y).scale, high > low else { return }
        let size = lines.map { measure($0.text, .axisLabel) }, line = measure("0", .axisLabel).height
        let length = max(1, horizontal ? width - beside : height - 3 * line)
        // Beside an upright line its name may stand on either side, over a level one it stands above.
        let room = horizontal ? 4 : (size.map(\.height).max() ?? 0) + 4
        let most = lines.map(\.value).max() ?? high, least = lines.map(\.value).min() ?? low
        let lower = min(low, least), upper = max(high, lower + (most - lower) * length / max(1, length - room))
        guard lower < low || upper > high else { return }
        if horizontal { panel.x.scale = .number(lower: lower, upper: upper) } else { panel.y.scale = .number(lower: lower, upper: upper) }
    }
}
