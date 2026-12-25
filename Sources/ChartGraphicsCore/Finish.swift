// SPDX-License-Identifier: Apache-2.0

/// How far a drawing goes beyond the plain plan so that it reads faster. A finish never moves a mark off its value:
/// it writes names and values beside the marks, leaves out what they replace, and shortens axes that run past the data.
public struct ChartFinish: Hashable, Sendable, Codable {
    public enum Labels: String, Hashable, Sendable, Codable {
        case never
        /// Only where every one of them fits. Otherwise the axis or the legend stays.
        case whenReadable
    }
    /// The colour of text on a filled mark that stands for a category or a single measure.
    public enum FillText: String, Hashable, Sendable, Codable {
        /// Label or background colour, whichever has more contrast.
        case strongest
        /// White from a contrast of 3 on, as on Apple's blue. Otherwise the strongest.
        case white
    }
    /// Values at the ends of bars, totals over stacks. Values replace the value axis.
    public var valueLabels: Labels
    /// Names at the ends of lines and areas. They replace the legend and the dashes.
    public var seriesNames: Labels
    public var fillText: FillText
    /// Numbers on axes and units have the quiet colour, bars stand square on their baseline, lines are stronger,
    /// and an axis with lines or areas ends with the data.
    public var refinesMarks: Bool

    public init(valueLabels: Labels = .never, seriesNames: Labels = .never, fillText: FillText = .strongest, refinesMarks: Bool = false) {
        (self.valueLabels, self.seriesNames, self.fillText, self.refinesMarks) = (valueLabels, seriesNames, fillText, refinesMarks)
    }
    /// The plan as it is.
    public static let plain = ChartFinish()
    public static let refined = ChartFinish(valueLabels: .whenReadable, seriesNames: .whenReadable, fillText: .white, refinesMarks: true)
}

/// A panel as a finish draws it in one size.
public struct FinishedPanel: Hashable, Sendable {
    /// Text beside the end of a mark, in the room that the finish made for it inside the plot.
    public struct End: Hashable, Sendable {
        public enum Side: String, Hashable, Sendable { case leading, trailing, above, below }
        public var text: String
        public var x: PlanValue
        public var y: PlanValue
        public var side: Side
        /// The colour of the mark that the text names, or the label colour.
        public var role: ColorRole
    }
    public var panel: Panel
    /// Written above the plot, because the axis that said it is gone.
    public var caption: String?
    public var values: [End] = []
    /// Names of series. They may move along the edge of the plot so that none covers another.
    public var names: [End] = []
    /// Where horizontal lines of the grid stop, in units of the x axis. `nil` is the end of the plot.
    public var gridEnd: Double?

    init(_ panel: Panel) { self.panel = panel }
}

extension ChartPlan {
    public typealias Measure = (_ text: String, _ role: TextRole) -> (width: Double, height: Double)
    /// Between a mark and its value, and between the end of a line and its name.
    static let endGap = 6.0

    /// The names that stand at the ends of lines or areas instead of in the legend, or an empty list.
    /// That works for one panel with up to eight series that all reach its last tenth, and with names that leave most of the width to the lines.
    public func namesAtEnds(_ finish: ChartFinish, width: Double, measure: Measure) -> [String] {
        guard finish.seriesNames == .whenReadable, panels.count == 1, (2...8).contains(legend.count) else { return [] }
        let ends = seriesEnds(panels[0])
        let last = ends.values.map(\.x).max() ?? 0, first = panels[0].firstCoordinate ?? last
        guard ends.count == legend.count, ends.values.allSatisfy({ last - $0.x <= (last - first) * 0.1 }) else { return [] }
        guard nameRoom(measure) < width * 0.4 else { return [] }
        return legend.map(\.label)
    }

    private func nameRoom(_ measure: Measure) -> Double {
        (legend.map { measure($0.label, .legendLabel).width }.max() ?? 0) + Self.endGap + 4
    }

    /// The last point of every series in the legend, for areas in the middle of their band.
    private func seriesEnds(_ panel: Panel) -> [String: PlanPoint] {
        var out: [String: PlanPoint] = [:]
        for entry in legend {
            for layer in panel.layers {
                switch layer {
                case .lines(let lines):
                    guard case .line = entry.swatch else { continue }
                    for p in lines.filter({ $0.paint.role == entry.paint.role }).compactMap(\.points.last) where p.x >= out[entry.label]?.x ?? -.infinity { out[entry.label] = p }
                case .areas(let areas):
                    guard case .fill = entry.swatch else { continue }
                    for s in areas.filter({ $0.paint.role == entry.paint.role }).compactMap(\.samples.last) where s.x >= out[entry.label]?.x ?? -.infinity {
                        out[entry.label] = PlanPoint(s.x, (s.low + s.high) / 2)
                    }
                default: continue
                }
            }
        }
        return out
    }

    /// One panel in a frame of `width` by `height` points.
    public func finished(_ index: Int, _ finish: ChartFinish, width: Double, height: Double, keepsDashes: Bool = false, measure: Measure) -> FinishedPanel {
        var out = FinishedPanel(panels[index])
        guard finish != .plain else { return out }
        let names = namesAtEnds(finish, width: width, measure: measure)
        if finish.refinesMarks {
            out.panel.trimAxis(numberFormat)
            out.panel.refineMarks(plainLines: !names.isEmpty && !keepsDashes)
        }
        // What the names on the y axis leave of the width.
        let beside: Double = {
            guard !out.panel.y.hidden else { return 0 }
            let texts: [String] = if case .category(let names) = out.panel.y.scale { names } else { out.panel.y.ticks.map(\.label) }
            return min(width * 0.35, (texts.map { measure($0, out.panel.y.role).width }.max() ?? 0) + 1) + 6
        }()
        if !names.isEmpty {
            let ends = seriesEnds(panels[index]), room = nameRoom(measure)
            out.names = legend.compactMap { entry in ends[entry.label].map { .init(text: entry.label, x: .number($0.x), y: .number($0.y), side: .trailing, role: entry.paint.role) } }
            if case .number(let low, let high) = out.panel.x.scale {
                out.gridEnd = high
                out.panel.x.scale = .number(lower: low, upper: high + room * (high - low) / max(1, width - beside - room))
                out.panel.endRules(low, high)
            }
        }
        if finish.valueLabels == .whenReadable { labelBars(&out, width: width, height: height, beside: beside, measure: measure) }
        return out
    }

    private func labelBars(_ out: inout FinishedPanel, width: Double, height: Double, beside: Double, measure: Measure) {
        // Other marks beside the bars, such as targets, need the axis.
        var found: (bars: [Layer.Bar], horizontal: Bool)?
        for layer in out.panel.layers {
            switch layer {
            case .bars(let bars, let horizontal) where found == nil: found = (bars, horizontal)
            case .rules: continue
            default: return
            }
        }
        guard let (bars, horizontal) = found, bars.allSatisfy({ $0.dodge == nil }) else { return }
        let axis = horizontal ? out.panel.x : out.panel.y, names = horizontal ? out.panel.y : out.panel.x
        guard case .category(let categories) = names.scale, case .number = axis.scale, !axis.ticks.contains(where: { $0.label.contains("%") }) else { return }
        let single = Set(bars.map(\.category)).count == bars.count && bars.allSatisfy { $0.start == 0 }
        let stacked = !single && bars.allSatisfy { $0.start >= 0 && $0.end >= $0.start } && bars.contains { $0.start == 0 }
        guard single || stacked, bars.allSatisfy({ $0.width == bars[0].width }) else { return }

        var ends: [(category: String, value: Double)] = []
        for bar in bars {
            if let i = ends.firstIndex(where: { $0.category == bar.category }) { ends[i].value = max(ends[i].value, bar.end) } else { ends.append((bar.category, bar.end)) }
        }
        let labels = ends.map { end in
            // A sum has no more digits than its parts need; `string` rounds the rest away.
            (category: end.category, value: end.value, text: single ? numberFormat.exact(end.value) : numberFormat.string(end.value))
        }
        let sizes = labels.map { measure($0.text, .axisLabel) }
        let line = sizes.map(\.height).max() ?? 0, widest = sizes.map(\.width).max() ?? 0
        let band = (horizontal ? height - 2 * line : width - beside) / Double(max(1, categories.count))
        guard horizontal ? line <= band * 1.05 : widest + 4 <= band else { return }

        let low = min(0, ends.map(\.value).min() ?? 0), high = max(0, ends.map(\.value).max() ?? 0)
        guard high > low else { return }
        func room(_ below: Bool) -> Double {
            let own = zip(labels, sizes).filter { ($0.0.value < 0) == below }.map { horizontal ? $0.1.width : $0.1.height }
            return own.max().map { $0 + Self.endGap } ?? 0
        }
        let (before, after) = (room(true), room(false))
        let length = max(1, (horizontal ? width - beside : height - 2 * line) - before - after)
        let unit = (high - low) / length
        out.values = labels.map { label in
            let side: FinishedPanel.End.Side = horizontal ? (label.value < 0 ? .leading : .trailing) : (label.value < 0 ? .below : .above)
            let value = PlanValue.number(label.value), name = PlanValue.category(label.category)
            return .init(text: label.text, x: horizontal ? value : name, y: horizontal ? name : value, side: side, role: .label)
        }
        // The axis of a stack stays, because it measures the pieces.
        guard single else {
            if case .number(let a, let b) = axis.scale, !horizontal { out.panel.y.scale = .number(lower: a, upper: max(b, high + after * (high - a) / max(1, height - 2 * line - after))) }
            return
        }
        var plain = axis
        plain.scale = .number(lower: low - before * unit, upper: high + after * unit)
        (plain.hidden, plain.grid) = (true, false)
        if horizontal { out.panel.x = plain } else { out.panel.y = plain }
        out.caption = axis.title.isEmpty ? nil : axis.title
    }
}

extension Panel {
    fileprivate var firstCoordinate: Double? { coordinates.min() }

    private var coordinates: [Double] {
        layers.flatMap { layer -> [Double] in
            switch layer {
            case .lines(let lines): lines.flatMap { $0.points.map(\.x) }
            case .areas(let areas): areas.flatMap { $0.samples.map(\.x) }
            default: []
            }
        }
    }

    /// An axis under lines or areas ends with the data. Whole numbers up to a dozen, such as months, all get a tick.
    fileprivate mutating func trimAxis(_ format: ChartNumberFormat) {
        let own = layers.allSatisfy { layer in
            switch layer {
            case .lines, .areas, .points, .rules, .labels: true
            default: false
            }
        }
        guard own, !equalUnits, x.isQuantitative, case .number(let a, let b) = x.scale, let low = coordinates.min(), let high = coordinates.max(),
              low < high, low >= a, high <= b, x.ticks.allSatisfy({ format.exact($0.value) == $0.label }) else { return }
        // Points without a line may lie further out.
        for case .points(let points) in layers {
            guard points.allSatisfy({ if case .number(let v) = $0.x { v >= low && v <= high } else { false } }) else { return }
        }
        x.scale = .number(lower: low, upper: high)
        let whole = coordinates.allSatisfy { $0 == $0.rounded() }
        if whole, high - low <= 12 {
            x.ticks = stride(from: low, through: high, by: 1).map { Tick($0, format.exact($0)) }
        } else {
            x.ticks = Ticks.nice(low, high, format: format, extend: false).ticks
        }
    }

    /// Rules across the whole plot stop with the data, before the names at its side.
    fileprivate mutating func endRules(_ low: Double, _ high: Double) {
        layers = layers.map { layer in
            guard case .rules(let rules) = layer else { return layer }
            return .rules(rules.map { rule in
                guard rule.direction == .horizontal, rule.from == nil, rule.to == nil else { return rule }
                var rule = rule
                (rule.from, rule.to) = (low, high)
                return rule
            })
        }
    }

    /// Lines get stronger and lose the dots on their points; the last one stays. Dots without a line stay too.
    fileprivate mutating func refineMarks(plainLines: Bool) {
        func isData(_ role: ColorRole) -> Bool { if case .categorical = role { true } else { role == .area } }
        var drawn: [ColorRole: Set<PlanPoint>] = [:], last: [ColorRole: PlanPoint] = [:]
        for case .lines(let lines) in layers {
            for line in lines where isData(line.paint.role) {
                drawn[line.paint.role, default: []].formUnion(line.points)
                if let end = line.points.last, end.x >= last[line.paint.role]?.x ?? -.infinity { last[line.paint.role] = end }
            }
        }
        layers = layers.compactMap { layer in
            switch layer {
            case .lines(let lines):
                return .lines(lines.map { line in
                    guard isData(line.paint.role), line.stroke.width == nil else { return line }
                    var line = line
                    line.stroke.width = 2.25
                    if plainLines { line.stroke.dash = [] }
                    return line
                })
            case .points(let points) where !drawn.isEmpty:
                let kept = points.compactMap { point -> Layer.Point? in
                    guard case .number(let x) = point.x, case .number(let y) = point.y, drawn[point.paint.role]?.contains(PlanPoint(x, y)) == true else { return point }
                    guard last[point.paint.role] == PlanPoint(x, y) else { return nil }
                    var point = point
                    (point.radius, point.outlined) = (4, true)
                    if plainLines { point.symbol = .circle }
                    return point
                }
                return kept.isEmpty ? nil : .points(kept)
            case .points(let points) where points.allSatisfy({ $0.radius == 3.5 }):
                // Many observations need smaller dots, few can have larger ones. The edge keeps neighbours apart.
                let radius = points.count <= 40 ? 4.5 : points.count <= 150 ? 3.75 : 3
                return .points(points.map { var p = $0; (p.radius, p.outlined) = (radius, true); return p })
            default: return layer
            }
        }
    }
}

extension AxisLabelLayout {
    /// Every n-th name of a long row of whole numbers, such as hours or days, keeps its label. Other names all stay.
    public static func thinned(_ axis: Axis, widths: [Double], plotWidth: Double) -> AxisLabelLayout? {
        guard case .category(let names) = axis.scale, names.count > 8, let widest = widths.max(), names.allSatisfy({ Int($0) != nil }) else { return nil }
        let step = max(1, Int(((widest + 14) * Double(names.count) / max(1, plotWidth)).rounded(.up)))
        return step == 1 ? .horizontal : .thinned(step)
    }
}

/// Moves texts of one height apart as little as possible.
public enum LabelSpread {
    /// `centers` are the wished places. The result has the same order, `height` between neighbours, and lies within
    /// `low...high`; `nil` when there is not enough room.
    public static func places(_ centers: [Double], height: Double, low: Double, high: Double) -> [Double]? {
        guard Double(centers.count) * height <= high - low + 1e-9 else { return nil }
        let order = centers.indices.sorted { (centers[$0], $0) < (centers[$1], $1) }
        // Texts that would touch form a block around the mean of their wishes.
        var blocks: [(sum: Double, count: Int)] = []
        func top(_ block: (sum: Double, count: Int)) -> Double {
            let length = Double(block.count) * height
            return min(max(block.sum / Double(block.count) - length / 2, low), high - length)
        }
        for i in order {
            blocks.append((centers[i], 1))
            while blocks.count > 1, top(blocks[blocks.count - 2]) + Double(blocks[blocks.count - 2].count) * height > top(blocks[blocks.count - 1]) + 1e-9 {
                let last = blocks.removeLast()
                blocks[blocks.count - 1].sum += last.sum
                blocks[blocks.count - 1].count += last.count
            }
        }
        var out = [Double](repeating: 0, count: centers.count), next = 0
        for block in blocks {
            for k in 0..<block.count { out[order[next]] = top(block) + (Double(k) + 0.5) * height; next += 1 }
        }
        return out
    }
}
