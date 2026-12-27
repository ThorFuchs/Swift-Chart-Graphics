// SPDX-License-Identifier: Apache-2.0

/// What the refined finish changes in series over time, before any size is known.
extension ChartPlan {
    /// References step back behind the data, scales of round charts behind their marks, and outlines are as strong as lines.
    var refinedSeries: ChartPlan {
        let isSeries = selector.hasPrefix("indexed-series/")
        guard isSeries || selector == "keyed-measures/bar/pareto-column" else { return self }
        let kind = isSeries ? String(selector.dropFirst("indexed-series/".count)) : ""
        /// The second series of this chart is a plan or a target, not another measurement.
        let planned = kind == "line/series-with-reference" ? ColorRole.categorical(1) : nil
        func quiet(_ paint: Paint, dashed: Bool) -> Paint {
            paint.role == planned || (dashed && paint.role == .label && !kind.hasPrefix("funnel/")) ? Paint(.muted, opacity: paint.opacity) : paint
        }
        let panels = panels.map { panel in
            var panel = panel
            panel.layers = panel.layers.flatMap { layer -> [Layer] in
                switch layer {
                case .lines(let lines):
                    let own = lines.map { line in
                        var line = line
                        line.paint = quiet(line.paint, dashed: !line.stroke.dash.isEmpty)
                        // The measured course is the strongest line, whatever its colour.
                        if kind == "difference/difference-area", line.paint.role == .label { line.stroke.width = 2.25 }
                        if kind == "timeline/route-time-diagram" { line.stroke.dash = [] }
                        return line
                    }
                    if kind == "signal-ridge/ordered-signal-ridgeline", let fills = Self.lanes(lines, panel.y) { return [.areas(fills), .lines(own)] }
                    return [.lines(own)]
                case .points(let points):
                    // A clear outline needs no dots, and many of them would hide it.
                    if kind == "line/weighted-series-path" || (kind == "model-diagnostic/roc-curve" && points.count > 12), panel.joins(points) { return [] }
                    return [.points(points.map { point in
                        var point = point
                        point.paint = quiet(point.paint, dashed: false)
                        if ["model-diagnostic/roc-curve", "directional/directional-line-profile"].contains(kind) { (point.radius, point.outlined) = (3.5, true) }
                        if kind == "timeline/route-time-diagram" { point.symbol = .circle }
                        return point
                    })]
                case .rules(let rules):
                    if kind == "difference/interval-range-series", rules.count > 24 { return [] }
                    return [.rules(rules.map { rule in
                        var rule = rule
                        rule.paint = quiet(rule.paint, dashed: !rule.stroke.dash.isEmpty)
                        if kind.hasPrefix("financial/"), rule.paint.role == .label { rule.paint = Paint(.muted) }
                        // The band shows the range, the lines in it only where it was observed.
                        if kind == "difference/interval-range-series", rules.count > 1 { (rule.paint.opacity, rule.stroke) = (0.4, .hairline) }
                        return rule
                    })]
                case .areas(let areas) where kind == "difference/interval-range-series":
                    return [layer, .shapes(areas.flatMap { area in
                        [("low", area.samples.map { PlanPoint($0.x, $0.low) }), ("high", area.samples.map { PlanPoint($0.x, $0.high) })].map { name, points in
                            Layer.Shape(id: "\(area.id)-\(name)", steps: Geometry.polyline(points), line: Paint(.area), stroke: Stroke(width: 1.75))
                        }
                    })]
                case .shapes(let shapes) where ["model-diagnostic/roc-curve", "directional/directional-line-profile"].contains(kind):
                    return [.shapes(shapes.map { shape in
                        var shape = shape
                        if shape.line?.role == .area { shape.stroke.width = 2.25 }
                        return shape
                    })]
                case .labels(let labels) where kind == "directional/directional-line-profile" || kind == "bar/radial-seasonal-bars":
                    // Numbers of the rings stand on a patch, names of the spokes do not.
                    return [.labels(labels.map { label in
                        var label = label
                        if label.backed { label.paint = Paint(.muted) }
                        return label
                    })]
                default: return [layer]
                }
            }
            return panel
        }
        let legend = legend.map { entry in
            var entry = entry
            guard case .line(var stroke) = entry.swatch else { return entry }
            entry.paint = quiet(entry.paint, dashed: !stroke.dash.isEmpty)
            if kind == "timeline/route-time-diagram" { stroke.dash = [] }
            if kind == "difference/difference-area", entry.paint.role == .label { stroke.width = 2.25 }
            entry.swatch = .line(stroke)
            return entry
        }
        return with(panels: panels, legend: legend)
    }

    /// The same plan with other marks.
    func with(panels: [Panel], legend: [LegendEntry]) -> ChartPlan {
        ChartPlan(selector: selector, family: family, sourceFrame: sourceFrame, panels: panels, panelColumns: panelColumns, legend: legend,
                  colorScale: colorScale, notes: notes, subject: subject, diagnostics: diagnostics, items: items, table: table, summary: summary, numberFormat: numberFormat)
    }

    /// A pale area between every lane and its line. A line that goes below its lane gets none, because the area would cross it.
    private static func lanes(_ lines: [Layer.Line], _ axis: Axis) -> [Layer.Area]? {
        let fills = lines.compactMap { line -> Layer.Area? in
            guard let lane = axis.ticks.first(where: { $0.label == line.id })?.value, line.points.allSatisfy({ $0.y >= lane }) else { return nil }
            return Layer.Area(id: line.id, samples: line.points.map { .init(x: $0.x, low: lane, high: $0.y) }, paint: Paint(.area, opacity: 0.16))
        }
        return fills.count == lines.count ? fills : nil
    }

    /// The chart keeps the dots on all of its points, because every one is a reading of its own.
    var keepsDots: Bool {
        ["indexed-series/rank-change/", "indexed-series/line/residual-over-time", "keyed-measures/bar/pareto-column"].contains(where: selector.hasPrefix)
    }

    /// Names at the right end of a rank chart: in the colour of the line and beside the plot instead of on it.
    func moveRankNames(_ out: inout FinishedPanel, width: Double, beside: Double, measure: Measure) {
        guard selector == "indexed-series/rank-change/rank-bump-series", case .number(let low, let high) = out.panel.x.scale else { return }
        let labels = out.panel.layers.flatMap { if case .labels(let labels) = $0 { labels } else { [Layer.Label]() } }
        let marks = out.panel.layers.flatMap { if case .points(let points) = $0 { points } else { [Layer.Point]() } }
        let last = out.panel.coordinates.max() ?? high, room = (labels.map { measure($0.text, .legendLabel).width }.max() ?? 0) + Self.endGap + 8
        // An entity that leaves earlier has its name where its line ends.
        guard !labels.isEmpty, room < width * 0.4, labels.allSatisfy({ $0.x == .number(last) }) else { return }
        out.names = labels.map { label in
            .init(text: label.text, x: label.x, y: label.y, side: .trailing, role: marks.last { $0.x == label.x && $0.y == label.y }?.paint.role ?? .label)
        }
        out.panel.layers.removeAll { if case .labels = $0 { true } else { false } }
        out.panel.layers = out.panel.layers.map { layer in
            guard case .lines(let lines) = layer else { return layer }
            return .lines(lines.map { var line = $0; line.stroke.dash = []; return line })
        }
        out.gridEnd = last
        out.panel.x.scale = .number(lower: low, upper: last + room * (last - low) / max(1, width - beside - room))
    }

    /// Names with their values on both sides of a slope chart. They replace its axis and move apart where the values are close.
    func labelSlopes(_ out: inout FinishedPanel, width: Double, height: Double, measure: Measure) {
        guard selector == "indexed-series/rank-change/slope-comparison", case .number(let low, let high) = out.panel.y.scale, high > low,
              case .number(let from, let to) = out.panel.x.scale, to > from else { return }
        let labels = out.panel.layers.flatMap { if case .labels(let labels) = $0 { labels } else { [Layer.Label]() } }
        let radius = 4.0, line = measure("0", .axisLabel).height, point = (high - low) / max(1, height - 3 * line)
        var ends: [FinishedPanel.End] = [], side = min(-from, to - 1) / (to - from) * width
        for anchor in [Layer.Label.Anchor.leading, .trailing] {
            let own = labels.filter { $0.anchor == anchor }
            let values = own.compactMap { if case .number(let v) = $0.y { v } else { nil } }
            guard values.count == own.count, let places = LabelSpread.places(values, height: line * point, low: low - line * point / 2, high: high + line * point / 2) else { return }
            for (i, label) in own.enumerated() {
                let number = numberFormat.grouped(numberFormat.exact(values[i])), text = anchor == .leading ? "\(label.text)  \(number)" : "\(number)  \(label.text)"
                side = max(side, measure(text, .axisLabel).width + Self.endGap + radius)
                ends.append(.init(text: text, x: label.x, y: .number(places[i]), side: anchor == .leading ? .leading : .trailing))
            }
        }
        // The lines keep at least a quarter of the width.
        guard !ends.isEmpty, ends.count == labels.count, side <= width * 0.375 else { return }
        out.panel.x.scale = .number(lower: -side / (width - 2 * side), upper: 1 + side / (width - 2 * side))
        out.panel.layers.removeAll { if case .labels = $0 { true } else { false } }
        out.panel.layers.insert(.rules([0, 1].map { Layer.Rule(direction: .vertical, at: .number($0), paint: Paint(.stroke), stroke: .hairline) }), at: 0)
        (out.values, out.markRadius) = (ends, radius)
        out.caption = out.panel.y.title.isEmpty ? nil : out.panel.y.title
        (out.panel.y.hidden, out.panel.y.grid) = (true, false)
    }
}

extension Panel {
    /// Whether outlines that can be seen pass through all of these points, so that none of them stands alone.
    fileprivate func joins(_ points: [Layer.Point]) -> Bool {
        let ends = Set(layers.flatMap { if case .shapes(let shapes) = $0 { shapes } else { [Layer.Shape]() } }.filter { $0.stroke.width ?? 1 >= 0.75 }.flatMap(\.steps).compactMap { step -> PlanPoint? in
            switch step {
            case .move(let p), .line(let p): p
            default: nil
            }
        })
        return points.allSatisfy { if case .number(let x) = $0.x, case .number(let y) = $0.y { ends.contains(PlanPoint(x, y)) } else { false } }
    }
}
