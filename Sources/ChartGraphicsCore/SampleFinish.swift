// SPDX-License-Identifier: Apache-2.0

/// What the refined finish changes in distributions and scatter plots.
extension ChartPlan {
    /// References, frames and models step back behind the observations, and dots get a size that shows each of them.
    var refinedSamples: ChartPlan {
        guard selector.hasPrefix("sample-populations/") || selector.hasPrefix("multivariate-observations/") else { return self }
        let kind = String(selector.split(separator: "/").last ?? "")
        /// The second curve is a model, not another measurement.
        let model = kind == "empirical-theoretical-density" ? ColorRole.categorical(1) : nil
        func quiet(_ paint: Paint, _ stroke: Stroke) -> Paint {
            paint.role == model || (paint.role == .label && !stroke.dash.isEmpty) ? Paint(.muted, opacity: paint.opacity) : paint
        }
        let refined = panels.map { panel in
            var panel = panel
            if kind == "text-scatter" { panel.x.grid = false }
            panel.layers = panel.layers.compactMap { layer in
                switch layer {
                case .lines(let lines):
                    return .lines(lines.map { line in
                        var line = line
                        line.paint = quiet(line.paint, line.stroke)
                        if line.paint.role == .muted || line.id.hasPrefix("outline:") { line.stroke.width = 1.75 }
                        return line
                    })
                case .rules(let rules):
                    return .rules(rules.map { rule in
                        var rule = rule
                        rule.paint = quiet(rule.paint, rule.stroke)
                        // A pale band shows how far the estimate may be off, the dot on it what was estimated.
                        if ["forest-effect-interval", "point-interval-estimate"].contains(kind), rule.paint.role == .area { (rule.paint.opacity, rule.stroke.width) = (0.35, 5) }
                        if kind == "parallel-coordinate-profile" { rule.paint = Paint(.stroke) }
                        return rule
                    })
                case .points(let points):
                    // Steps and curves show all of their values without dots.
                    if ["cumulative-distribution", "empirical-cdf", "empirical-theoretical-density"].contains(kind), points.count > 1 { return nil }
                    return .points(points.map { point in
                        var point = point
                        switch kind {
                        // Only the declared size changes, 4 and 3 px, not one that was asked for. `refineMarks` adapts 3.5 to the number of dots.
                        case "xy-scatter" where point.radius == 3, "quadrant-reference-scatter" where point.radius == 3, "bounded-observation-zones", "polar-position-scatter":
                            (point.radius, point.paint.opacity) = (3.5, 1)
                        case "ordinal-strip-plot" where point.radius == 2.25, "grouped-strip-with-summary":
                            (point.radius, point.paint.opacity) = (panel.crowd <= 12 ? 4.5 : panel.crowd <= 40 ? 3.5 : 2.5, 0.5)
                        case "forest-effect-interval", "point-interval-estimate": (point.radius, point.outlined) = (5, true)
                        case "radar-profile": (point.radius, point.outlined) = (3.5, true)
                        // Rims of the background colour would cover the neighbours of dots that lie this close.
                        case let name where name.contains("quantile") && points.count > 30: (point.radius, point.outlined, point.paint.opacity) = (3, false, 0.6)
                        case "ternary-composition": (point.radius, point.outlined) = (4.5, true)
                        default: break
                        }
                        return point
                    })
                case .shapes(let shapes) where kind == "violin-density":
                    // An outline would draw a long spike where hardly anything was observed.
                    return .shapes(shapes.map { shape in
                        guard shape.fill?.role == .area else { return shape }
                        var shape = shape
                        (shape.fill, shape.line) = (Paint(.area, opacity: 0.6), nil)
                        return shape
                    })
                case .shapes(let shapes) where kind == "radar-profile" || kind == "ternary-composition":
                    return .shapes(shapes.map { shape in
                        var shape = shape
                        if shape.fill != nil, shape.line != nil { shape.stroke.width = 2 }
                        if shape.id == "simplex" { shape.line = Paint(.muted) }
                        return shape
                    })
                default: return layer
                }
            }
            return panel
        }
        let entries = legend.map { entry in
            var entry = entry
            if case .line(let stroke) = entry.swatch { entry.paint = quiet(entry.paint, stroke) }
            if kind == "grouped-strip-with-summary", entry.paint.role == .area { entry.paint.opacity = 0.5 }
            return entry
        }
        return with(panels: refined, legend: entries)
    }

    /// Series that a legend names while their outlines or steps stand on each other. Dashes would hide where they turn.
    var drawsSolid: Bool {
        ["radar-profile", "empirical-cdf", "overlapping-density-curves", "overlapping-frequency-histogram", "relative-frequency-histogram",
         "group-convex-hull", "planar-route-paths", "combined-period-series"].contains { selector.hasSuffix("/" + $0) }
    }

    /// Whether curves have their names at their peaks. They all end near zero, where names would only pile up.
    var hasPeaks: Bool { selector == "sample-populations/density/overlapping-density-curves" }

    /// Names over the peaks of curves, or an empty list where one would stand on another name or on a curve.
    func peakNames(_ panel: Panel, width: Double, measure: Measure) -> [FinishedPanel.End] {
        guard case .number(let low, let high) = panel.x.scale, high > low, width > 0 else { return [] }
        let lines = panel.layers.flatMap { if case .lines(let lines) = $0 { lines } else { [Layer.Line]() } }
        var out: [(name: FinishedPanel.End, from: Double, to: Double, top: Double)] = []
        for entry in legend {
            guard let line = lines.first(where: { $0.paint.role == entry.paint.role }), let top = line.points.map(\.y).max() else { return [] }
            // The middle of a flat top.
            let flat = line.points.filter { $0.y == top }.map(\.x), x = ((flat.first ?? 0) + (flat.last ?? 0)) / 2
            let half = (measure(entry.label, .legendLabel).width / 2 + 4) * (high - low) / width
            guard x - half >= low, x + half <= high else { return [] }
            out.append((.init(text: entry.label, x: .number(x), y: .number(top), side: .above, role: entry.paint.role), x - half, x + half, top))
        }
        for (i, a) in out.enumerated() {
            guard out[..<i].allSatisfy({ $0.to <= a.from || a.to <= $0.from }) else { return [] }
            // A curve that is lower all along the name stays below it.
            guard lines.filter({ $0.paint.role != a.name.role }).allSatisfy({ line in zip(line.points, line.points.dropFirst()).allSatisfy { $1.x < a.from || $0.x > a.to || max($0.y, $1.y) < a.top } }) else { return [] }
        }
        return out.map(\.name)
    }

    /// Dots of a stack touch each other from the baseline on, as large as the plot allows.
    func fillStacks(_ out: inout FinishedPanel, width: Double, height: Double, measure: Measure) {
        guard selector == "sample-populations/dot/stacked-observation-dots", case .number(let low, let high) = out.panel.x.scale, high > low, case .number(let base, let top) = out.panel.y.scale else { return }
        let points = out.panel.layers.flatMap { if case .points(let points) = $0 { points } else { [Layer.Point]() } }
        let places = Set(points.compactMap { if case .number(let x) = $0.x { x } else { nil } }).sorted()
        // A radius above the default was asked for.
        guard points.allSatisfy({ $0.radius <= 3.75 }), places.count + points.count > 2 else { return }
        let gap = zip(places, places.dropFirst()).map { $1 - $0 }.min() ?? high - low
        // Values that lie close together overlap rather than shrink to specks beside one far value.
        let plot = max(1, height - 3 * measure("0", .axisLabel).height), side = min(plot / (top - base), max(10, gap * width / (high - low)), 24)
        out.panel.y.scale = .number(lower: base, upper: max(top, base + plot / side))
        // Numbers keep the height of a line between them.
        let line = measure("0", .axisLabel).height / side
        var last = -Double.infinity
        out.panel.y.ticks = out.panel.y.ticks.filter { tick in
            guard tick.value - last >= line else { return false }
            last = tick.value
            return true
        }
        out.panel.layers = out.panel.layers.map { layer in
            guard case .points(let points) = layer else { return layer }
            return .points(points.map { var point = $0; point.radius = max(1.5, side * 0.46); return point })
        }
    }
}

extension Panel {
    /// A panel of a few lines of text in height has smaller dots, and fewer numbers beside it.
    mutating func fitSmall(height: Double, line: Double) {
        // Title, numbers and units take about four lines.
        let plot = height - 4 * line
        guard case .number(let low, let high) = y.scale, high > low, !y.hidden, y.isQuantitative, y.ticks.count > 2, plot < 90 else { return }
        let step = zip(y.ticks, y.ticks.dropFirst()).map { $1.value - $0.value }.min() ?? 0
        let every = Int((line / max(1, step * max(line, plot) / (high - low))).rounded(.up))
        if every > 1 { y.ticks = y.ticks.enumerated().filter { $0.offset % every == 0 }.map(\.element) }
        layers = layers.map { layer in
            guard case .points(let points) = layer, points.count > 1 else { return layer }
            return .points(points.map { var point = $0; point.radius = min(point.radius, max(1.75, plot / 25)); return point })
        }
    }

    /// The most dots over one category.
    fileprivate var crowd: Int {
        let points = layers.flatMap { if case .points(let points) = $0 { points } else { [Layer.Point]() } }
        return Dictionary(grouping: points, by: \.x).values.map(\.count).max() ?? 0
    }
}
