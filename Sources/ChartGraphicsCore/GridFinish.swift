// SPDX-License-Identifier: Apache-2.0

/// What the refined finish changes in grids, fields, networks and hierarchies.
extension ChartPlan {
    /// Connections and containers step back behind what they connect and contain.
    var refinedGrids: ChartPlan {
        guard ["fields/", "graphs/", "indexed-grids/", "trees/"].contains(where: selector.hasPrefix) else { return self }
        let kind = String(selector.split(separator: "/").last ?? "")
        return with(panels: panels.map { panel in
            var panel = panel
            switch kind {
            // Arrows start on the lines of the grid, which would run through them.
            case "vector-field": (panel.x.grid, panel.y.grid) = (false, false)
            case "seat-grid":
                // An aisle has no seats, so it needs no number.
                let seats = Set(panel.layers.flatMap { if case .blocks(let blocks) = $0 { blocks } else { [Layer.Block]() } }.map { (($0.x1 + $0.x2) / 2).rounded() })
                panel.x.ticks.removeAll { !seats.contains($0.value) }
            case "ordinal-bubble-matrix":
                if case .category(let rows) = panel.y.scale {
                    panel.layers.insert(.rules(rows.map { Layer.Rule(direction: .horizontal, at: .category($0), paint: Paint(.stroke), stroke: .hairline) }), at: 0)
                }
            default: break
            }
            panel.layers = panel.layers.map { layer in
                switch layer {
                case .points(let points):
                    return .points(points.map { point in
                        var point = point
                        switch kind {
                        case "arc-network": (point.radius, point.paint) = (5, Paint(.area))
                        case "categorical-field-raster": (point.radius, point.paint.opacity) = (1.5, 0.7)
                        case "vector-field" where point.symbol == .circle: point.radius = 1.25
                        default: break
                        }
                        return point
                    })
                case .arrows(let arrows) where kind == "directed-network":
                    return .arrows(arrows.map { var arrow = $0; arrow.paint.opacity = 0.65; return arrow })
                case .shapes(let shapes):
                    return .shapes(shapes.map { shape in
                        var shape = shape
                        switch kind {
                        case "positioned-network": shape.line?.opacity = 0.5
                        case "cluster-dendrogram": shape.line = Paint(.muted, opacity: 0.5)
                        // The areas say enough. Lines around them would be the strongest marks.
                        case "weighted-packed-containment": shape.line = nil
                        case "group-convex-hull": shape.stroke.width = 1.75
                        default: break
                        }
                        return shape
                    })
                case .labels(let labels) where kind == "weighted-packed-containment":
                    // The names of groups stand where their circle is narrow, but their glyphs are lower than their line.
                    return .labels(labels.map { label in
                        guard label.paint.role == .contrast(on: .missing), let fit = label.fit else { return label }
                        var label = label
                        label.fit = PlanPoint(fit.x, fit.y * 1.25)
                        return label
                    })
                default: return layer
                }
            }
            return panel
        }, legend: legend)
    }

    /// Names under the nodes of arcs stand in up to three rows when one row does not hold them.
    func stepNames(_ out: inout FinishedPanel, width: Double, height: Double, measure: Measure) {
        guard selector == "graphs/network/arc-network" else { return }
        let widest = out.panel.layers.flatMap { if case .labels(let labels) = $0 { labels } else { [Layer.Label]() } }.map { measure($0.text, $0.role).width }.max() ?? 0
        // The outer names reach beyond their nodes.
        if case .number(let low, let high) = out.panel.x.scale, high > low, width > 2 * widest {
            let aside = widest / 2 * (high - low) / (width - widest) + 0.05
            if aside > 0.5 { out.panel.x.scale = .number(lower: low + 0.5 - aside, upper: high - 0.5 + aside) }
        }
        let unit = PlotTransform(panel: out.panel, frame: PlanRect(x: 0, y: 0, width: width, height: height)).unit
        out.panel.layers = out.panel.layers.map { layer in
            guard case .labels(let labels) = layer else { return layer }
            let sizes = labels.map { measure($0.text, $0.role) }
            let rows = Int(min(3, (((sizes.map(\.width).max() ?? 0) + 6) / max(1, unit.x)).rounded(.up)))
            guard rows > 1 else { return layer }
            return .labels(labels.enumerated().map { i, label in
                var label = label
                label.distance += Double(i % rows) * sizes[i].height
                label.movable = false
                return label
            })
        }
    }
}
