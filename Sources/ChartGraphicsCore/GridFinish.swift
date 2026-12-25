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
                default: return layer
                }
            }
            return panel
        }, legend: legend)
    }
}
