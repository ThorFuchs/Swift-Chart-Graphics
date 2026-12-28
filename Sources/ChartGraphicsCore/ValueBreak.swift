// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A stretch of the value axis that is left out, so that one outlier does not flatten everything else.
/// Both sides of it keep the same scale. A panel with a break holds places on the shortened axis; `value` gives the number back.
public struct ValueBreak: Hashable, Sendable, Codable {
    /// The last value before the cut and the first one after it, both on the same side of zero.
    public let from: Double, to: Double
    /// The length of the cut on the shortened axis.
    public let gap: Double

    private var isBelow: Bool { to <= 0 }

    /// The place of a value. Within the cut it is proportional.
    public func place(_ value: Double) -> Double {
        if isBelow { return value >= to ? value : value > from ? to - (to - value) / (to - from) * gap : value + (to - from) - gap }
        return value <= from ? value : value < to ? from + (value - from) / (to - from) * gap : value - (to - from) + gap
    }

    /// The value at a place, without the noise of the calculation.
    public func value(_ place: Double) -> Double {
        let exact = if isBelow { place >= to ? place : place > to - gap ? to - (to - place) / gap * (to - from) : place - (to - from) + gap }
            else { place <= from ? place : place < from + gap ? from + (place - from) / gap * (to - from) : place + (to - from) - gap }
        return Double(String(format: "%.12g", exact)) ?? exact
    }

    /// The bounds of the cut on the shortened axis.
    var bounds: (low: Double, high: Double) { isBelow ? (to - gap, to) : (from, from + gap) }

    func crosses(_ start: Double, _ end: Double) -> Bool { min(start, end) <= bounds.low && max(start, end) >= bounds.high }
}

/// Reads `valueBreak` of a request and shortens the value axis of a plan.
enum ValueBreaks {
    static let selectors: Set<String> = [
        "keyed-measures/bar/vertical-category-column", "keyed-measures/bar/horizontal-ranked-bar", "keyed-measures/bar/grouped-column",
        "keyed-measures/bar/stacked-absolute-column", "keyed-measures/bar/horizontal-stacked-composition",
        "indexed-series/bar/ordinal-period-column", "indexed-series/bar/temporal-period-column", "indexed-series/waterfall/waterfall-contributions",
    ]
    private static let path = "/valueBreak"

    /// The bounds of the cut, or `nil` when `auto` finds no gap that is worth one.
    static func bounds(_ request: JSONValue, _ selector: String, _ panel: Panel, _ format: ChartNumberFormat) throws -> (from: Double, to: Double)? {
        guard selectors.contains(selector) else { throw ChartIssue(.unsupported, "'\(selector)' takes no break in its value axis", path: path) }
        let marks = marks(panel), lines = panel.valueLines?.map(\.value) ?? []
        if request.stringValue == "auto" { return automatic(marks.flatMap { [$0.start, $0.end] } + lines) }
        guard let members = request.objectValue else { throw ChartIssue(.schema, "expected 'auto' or an object with from and to", path: path) }
        if let extra = members.keys.sorted().first(where: { !["from", "to"].contains($0) }) { throw ChartIssue(.schema, "unknown field '\(extra)'", path: "\(path)/\(extra)") }
        func number(_ name: String) throws -> Double {
            guard let value = members[name]?.numberValue, value.isFinite else { throw ChartIssue(.schema, "expected a number", path: "\(path)/\(name)") }
            return value
        }
        let from = try number("from"), to = try number("to")
        guard from < to else { throw ChartIssue(.order, "a break ends above its start", path: "\(path)/to") }
        guard from > 0 || to < 0 else { throw ChartIssue(.range, "zero must stay on the axis, or the lengths mean nothing", path: "\(path)/from") }
        // A mark that ended in the cut would have no length to read.
        if let inside = marks.flatMap({ [$0.start, $0.end] }).first(where: { from > 0 ? $0 > from && $0 <= to : $0 >= from && $0 < to }) {
            throw ChartIssue(.range, "a mark ends at \(format.string(inside)), inside the break", path: path)
        }
        if let inside = lines.first(where: { from > 0 ? $0 > from && $0 <= to : $0 >= from && $0 < to }) {
            throw ChartIssue(.range, "a line lies at \(format.string(inside)), inside the break", path: path)
        }
        guard marks.contains(where: { min($0.start, $0.end) <= from && max($0.start, $0.end) >= to }) else {
            throw ChartIssue(.range, "no mark goes through the break", path: path)
        }
        return (from, to)
    }

    private static func marks(_ panel: Panel) -> [(start: Double, end: Double)] {
        panel.layers.flatMap { layer -> [(start: Double, end: Double)] in
            switch layer {
            case .bars(let bars, _): bars.map { ($0.start, $0.end) }
            case .blocks(let blocks): blocks.map { ($0.y1, $0.y2) }
            default: []
            }
        }
    }

    /// The widest gap between two ends of marks on one side of zero, if it takes half of the axis at least.
    private static func automatic(_ ends: [Double]) -> (from: Double, to: Double)? {
        let span = max(0, ends.max() ?? 0) - min(0, ends.min() ?? 0)
        var best: (from: Double, to: Double)?
        for sign in [1.0, -1.0] {
            let own = Set(ends.map { $0 * sign }.filter { $0 > 0 }).sorted()
            guard let most = own.last, let (a, b) = zip(own, own.dropFirst()).max(by: { $0.1 - $0.0 < $1.1 - $1.0 }) else { continue }
            // What stays of the axis decides how much of the marks must be seen on both sides of the cut.
            let room = 0.15 * (a + most - b), from = a + room, to = b - max(room, 0.1 * a)
            guard to - from >= span / 2, to - from > (best.map { $0.to - $0.from } ?? 0) else { continue }
            best = sign > 0 ? (from, to) : (-to, -from)
        }
        return best
    }

    /// The panel on the shortened axis.
    static func applied(_ cut: (from: Double, to: Double), _ panel: Panel, _ format: ChartNumberFormat) -> Panel {
        var panel = panel, horizontal = false
        for case .bars(_, let turned) in panel.layers { horizontal = turned }
        let ends = marks(panel).flatMap { [$0.start, $0.end] } + (panel.valueLines?.map(\.value) ?? []), low = min(0, ends.min() ?? 0), high = max(0, ends.max() ?? 0)
        let rest = high - low - (cut.to - cut.from), axis = ValueBreak(from: cut.from, to: cut.to, gap: rest * 0.07)
        func bar(_ bar: Layer.Bar) -> Layer.Bar { var bar = bar; (bar.start, bar.end) = (axis.place(bar.start), axis.place(bar.end)); return bar }
        let bars = panel.layers.flatMap { if case .bars(let bars, _) = $0 { bars } else { [Layer.Bar]() } }
        panel.layers = panel.layers.map { layer in
            switch layer {
            case .bars(let bars, let turned): .bars(bars.map(bar), horizontal: turned)
            case .blocks(let blocks): .blocks(blocks.map { var b = $0; (b.y1, b.y2) = (axis.place(b.y1), axis.place(b.y2)); return b })
            case .labels(let labels): .labels(labels.map { label in
                guard case .number(let y) = label.y else { return label }
                var label = label
                label.y = .number(axis.place(y))
                if label.anchor == .center, case .category(let name) = label.x, let own = bars.first(where: { $0.category == name && min($0.start, $0.end) <= y && y <= max($0.start, $0.end) }).map(bar) {
                    label.y = .number(axis.middle(own.start, own.end))
                }
                return label
            })
            case .shapes(let shapes): .shapes(shapes.map { shape in
                var shape = shape
                shape.steps = shape.steps.map { step in
                    switch step {
                    case .move(let p): .move(PlanPoint(p.x, axis.place(p.y)))
                    case .line(let p): .line(PlanPoint(p.x, axis.place(p.y)))
                    default: step
                    }
                }
                return shape
            })
            default: layer
            }
        }
        panel.changes = panel.changes?.map { change in
            var change = change
            (change.from.low, change.from.high) = (axis.place(change.from.low), axis.place(change.from.high))
            (change.to.low, change.to.high) = (axis.place(change.to.low), axis.place(change.to.high))
            return change
        }
        panel.valueLines = panel.valueLines?.map { var line = $0; line.value = axis.place(line.value); return line }
        // One step on both sides, or the same length would look like two amounts.
        let nice = Ticks.nice(0, rest, format: format).ticks, step = nice.count > 1 ? nice[1].value - nice[0].value : rest
        let first = (low / step - 1e-9).rounded(.up), last = (high / step - 1e-9).rounded(.up)
        func ticks(_ a: Double, _ b: Double) -> [Tick] {
            stride(from: (a / step - 1e-9).rounded(.up), through: (b / step + 1e-9).rounded(.down), by: 1).compactMap { i in
                let value = Double(String(format: "%.12g", i * step)) ?? i * step, place = axis.place(value)
                // A number beside the cut would run into its sign.
                guard value == 0 || min(abs(place - axis.bounds.low), abs(place - axis.bounds.high)) >= rest * 0.05 else { return nil }
                return Tick(place, format.exact(value == 0 ? 0 : value))
            }
        }
        let lower = low < 0 ? min(first * step, (low / step + 1e-9).rounded(.down) * step) : 0, upper = high > 0 ? last * step : 0
        var values = horizontal ? panel.x : panel.y
        values.scale = .number(lower: axis.place(lower), upper: axis.place(upper))
        values.ticks = ticks(lower, axis.from) + ticks(axis.to, upper)
        if horizontal { panel.x = values } else { panel.y = values }
        panel.valueBreak = axis
        return panel
    }
}

extension ValueBreak {
    /// The middle of a mark. Of a mark with a cut it is the middle of its longer part.
    func middle(_ start: Double, _ end: Double) -> Double {
        let (a, b) = (min(start, end), max(start, end))
        guard crosses(a, b) else { return (a + b) / 2 }
        return bounds.low - a >= b - bounds.high ? (a + bounds.low) / 2 : (b + bounds.high) / 2
    }
}

/// The signs of a break, in points.
public enum BreakLayout {
    public struct Sign: Hashable, Sendable {
        /// Covers the mark between the two edges.
        public let band: [PlanPoint]
        public let edges: [LabelLayout.Segment]
        /// Beside the ticks instead of on a mark.
        public let isOnAxis: Bool
    }

    public static func signs(_ panel: Panel, in t: PlotTransform) -> [Sign] {
        guard let axis = panel.valueBreak else { return [] }
        var horizontal = false
        for case .bars(_, let turned) in panel.layers { horizontal = turned }
        let frame = t.frame, bounds = axis.bounds
        guard let a = horizontal ? t.x(.number(bounds.low)) : t.y(.number(bounds.low)), let b = horizontal ? t.x(.number(bounds.high)) : t.y(.number(bounds.high)) else { return [] }
        let middle = (a + b) / 2, thick = min(max(abs(b - a) * 0.6, 4), 10)
        func sign(_ from: Double, _ to: Double, onAxis: Bool = false) -> Sign {
            // Both edges rise by the same amount, and stay within the cut.
            let rise = min((to - from) * 0.18, max(0, abs(b - a) - thick) / 2 + 2)
            func point(_ u: Double, _ v: Double) -> PlanPoint { horizontal ? PlanPoint(v, u) : PlanPoint(u, v) }
            let near = (point(from, middle + thick / 2 + rise), point(to, middle + thick / 2 - rise)), far = (point(from, middle - thick / 2 + rise), point(to, middle - thick / 2 - rise))
            return Sign(band: [near.0, near.1, far.1, far.0], edges: [.init(near.0, near.1), .init(far.0, far.1)], isOnAxis: onAxis)
        }
        var out: [Sign] = []
        var seen: Set<[String]> = []
        for layer in panel.layers {
            switch layer {
            case .bars(let bars, _):
                for bar in bars where axis.crosses(bar.start, bar.end) && seen.insert([bar.category, bar.dodge ?? ""]).inserted {
                    if let span = panel.span(of: bar, in: t, horizontal: horizontal) { out.append(sign(span.from - 1, span.to + 1)) }
                }
            case .blocks(let blocks):
                for block in blocks where axis.crosses(block.y1, block.y2) {
                    if let x = t.x(.number(block.x1)), let y = t.x(.number(block.x2)) { out.append(sign(min(x, y), max(x, y))) }
                }
            default: continue
            }
        }
        if !(horizontal ? panel.x : panel.y).hidden {
            let edge = horizontal ? frame.maxY : frame.x
            out.append(sign(edge - 5, edge + 5, onAxis: true))
        }
        return out
    }
}

extension Panel {
    /// The place that a bar takes across the values, in points.
    package func span(of bar: Layer.Bar, in t: PlotTransform, horizontal: Bool) -> (from: Double, to: Double)? {
        var groups: [String] = []
        for case .bars(let bars, _) in layers { for case let name? in bars.map(\.dodge) where !groups.contains(name) { groups.append(name) } }
        guard let place = horizontal ? t.y(.category(bar.category)) : t.x(.category(bar.category)) else { return nil }
        let band = horizontal ? t.unit.y : t.unit.x, slot = bar.dodge.flatMap { groups.firstIndex(of: $0) }
        let shift = slot.map { ((Double($0) + 0.5) / Double(groups.count) - 0.5) * ChartPlan.groupSpan } ?? 0
        let half = switch bar.width {
        case .ratio(let r): band * (slot == nil ? min(1, r) : ChartPlan.groupSpan / Double(groups.count)) / 2
        case .points(let width): width / 2
        case .inset(let inset): band / 2 - inset
        }
        return (place + shift * band - half, place + shift * band + half)
    }
}

extension FinishedPanel {
    /// The length of a mark with a cut is no measure any more, so its value always stands there.
    mutating func writeBrokenValues(_ format: ChartNumberFormat, width: Double, height: Double, measure: ChartPlan.Measure) {
        guard let axis = panel.valueBreak else { return }
        var groups: [String] = [], bars: [Layer.Bar] = [], horizontal = false
        for case .bars(let own, let turned) in panel.layers { (bars, horizontal) = (bars + own, turned) }
        for case let name? in bars.map(\.dodge) where !groups.contains(name) { groups.append(name) }
        func add(_ number: Double, _ place: PlanValue, _ at: Double, _ side: End.Side, shift: Double = 0, role: ColorRole = .label) {
            let value = PlanValue.number(at)
            values.append(.init(text: format.grouped(format.exact(number)), x: horizontal ? value : place, y: horizontal ? place : value, side: side, shift: shift, role: role))
        }
        let stacked = Set(bars.map { [$0.category, $0.dodge ?? ""] }).count < bars.count
        // Numbers of a waterfall are part of its plan.
        let written = !values.isEmpty || panel.layers.contains { if case .labels = $0 { true } else { false } }
        let labelled = panel.layers.contains { if case .labels = $0 { true } else { false } }
        for bar in bars where axis.crosses(bar.start, bar.end) {
            if stacked, !labelled {
                add(axis.value(bar.end) - axis.value(bar.start), .category(bar.category), axis.middle(bar.start, bar.end), .center, role: .contrast(on: bar.paint.role))
            } else if !written {
                let slot = bar.dodge.flatMap { groups.firstIndex(of: $0) }.map { ((Double($0) + 0.5) / Double(groups.count) - 0.5) * ChartPlan.groupSpan } ?? 0
                add(axis.value(bar.end), .category(bar.category), bar.end, horizontal ? (bar.end < 0 ? .leading : .trailing) : (bar.end < 0 ? .below : .above), shift: slot)
            }
        }
        guard !written else { return }
        for case .blocks(let blocks) in panel.layers {
            for block in blocks where axis.crosses(block.y1, block.y2) { add(axis.value(block.y2), .number((block.x1 + block.x2) / 2), block.y2, block.y2 < 0 ? .below : .above) }
        }
        // Room for these numbers beyond the ends of the axis.
        guard case .number(let low, let high) = (horizontal ? panel.x : panel.y).scale else { return }
        func room(_ side: End.Side) -> Double {
            values.filter { $0.side == side }.map { let size = measure($0.text, .axisLabel); return (horizontal ? size.width : size.height) + ChartPlan.endGap }.max() ?? 0
        }
        let after = room(horizontal ? .trailing : .above), before = room(horizontal ? .leading : .below), length = max(1, (horizontal ? width : height) - after - before)
        let scale = Axis.Scale.number(lower: low - before / length * (high - low), upper: high + after / length * (high - low))
        if horizontal { panel.x.scale = scale } else { panel.y.scale = scale }
    }
}
