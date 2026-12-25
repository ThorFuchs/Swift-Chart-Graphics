// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Scatter panels and grids.
extension Planner {
    static let cg09: [String: Recipe] = [
        "multivariate-observations/scatter/bounded-observation-zones": { input in
            let zone = (input.context["zone"]?.arrayValue ?? []).compactMap(\.numberValue)
            guard zone.count == 4 else { throw input.declaration("zone", "a zone is [x0, y0, x1, y1]") }
            guard zone[0] < zone[2], zone[1] < zone[3] else { throw input.declaration("zone", "zone bounds must increase") }
            let data = try points(input.rows, "x", "y")
            let inside = data.map { $0.x >= zone[0] && $0.x <= zone[2] && $0.y >= zone[1] && $0.y <= zone[3] }
            var b = Builder(input, .series)
            b.note("Zone: x from \(b.text(zone[0])) to \(b.text(zone[2])), y from \(b.text(zone[1])) to \(b.text(zone[3])), bounds included")
            b.panel(x: Builder.roomy(try b.values(input.isCurrent ? try input.text("xUnit") : "x", data.map(\.x) + [zone[0], zone[2]], grid: false), below: 0.03, above: 0.03),
                    y: Builder.roomy(try b.values(input.isCurrent ? try input.text("yUnit") : "y", data.map(\.y) + [zone[1], zone[3]], grid: false), below: 0.05, above: 0.05))
            b.add(.blocks([Layer.Block(id: "zone", x1: zone[0], x2: zone[2], y1: zone[1], y2: zone[3], paint: Paint(.missing))]))
            b.add(.points(zip(data, inside).enumerated().map { Layer.Point(id: "row\($0)", x: at($1.0.x), y: at($1.0.y), radius: 4, symbol: $1.1 ? .circle : .diamond, paint: Paint(.categorical($1.1 ? 0 : 2))) }))
            b.legend = [LegendEntry(label: "Zone", paint: Paint(.missing), swatch: .fill), LegendEntry(label: "Inside", paint: Paint(.categorical(0)), swatch: .symbol(.circle)), LegendEntry(label: "Outside", paint: Paint(.categorical(2)), swatch: .symbol(.diamond))]
            coincident(&b, data)
            for (row, p) in zip(input.rows, zip(data, inside)) { b.item(row, x: at(p.0.x), y: at(p.0.y), extra: p.1 ? "inside the zone" : "outside the zone") }
            return b.done()
        },
        "multivariate-observations/scatter/diverging-color-scatter": { input in
            var b = Builder(input, .series)
            b.note("Zero is \(try input.text("reference"))")
            let values = try input.rows.map { try $0.number("deviation") }
            let scale = try b.scale(.diverging, try input.text("deviationUnit"), values, legend: input.flag("showLegend"))
            try scatterPanel(&b, input, grid: true) { let v = try $0.number("deviation"); return v < 0 ? "below reference" : v > 0 ? "above reference" : "at reference" }
            b.add(.points(try zip(input.rows, values).map { row, v in
                Layer.Point(id: "row\(row.index)", x: at(try row.number("x")), y: at(try row.number("y")), radius: 5, symbol: v < 0 ? .triangleDown : v > 0 ? .triangle : .circle, paint: Paint(scale.role(v)), outlined: true)
            }))
            return b.done()
        },
        "multivariate-observations/scatter/faceted-scatter": { input in
            let names = try input.list("panels"), known = Set(names)
            if let row = try input.rows.first(where: { !known.contains(try $0.text("panel")) }) { throw row.issue(.order, "the panel is not declared", "panel") }
            var b = Builder(input, .facets)
            b.note("All panels share both scales")
            b.panelColumns = columns(names.count)
            let data = try points(input.rows, "x", "y")
            let x = Builder.roomy(try b.values(input.isCurrent ? try input.text("xUnit") : "x", data.map(\.x), count: 4), below: 0.04, above: 0.04), y = Builder.roomy(try b.values(input.isCurrent ? try input.text("yUnit") : "y", data.map(\.y)), below: 0.05, above: 0.05)
            for name in names {
                b.panel(name, x: x, y: y)
                let rows = try input.rows.filter { try $0.text("panel") == name }
                if rows.isEmpty { b.diagnose(.missing, "panel \(name) has no observations") }
                coincident(&b, rows.map { data[$0.index] }, in: name)
                b.add(.points(rows.map { Layer.Point(id: "row\($0.index)", x: at(data[$0.index].x), y: at(data[$0.index].y), radius: 3.5, paint: Paint(.area)) }))
                for row in rows { b.item(row, x: at(data[row.index].x), y: at(data[row.index].y)) }
            }
            return b.done()
        },
        "multivariate-observations/scatter/text-scatter": { input in
            let units = input.context["axisUnits"]?.arrayValue?.compactMap(\.stringValue) ?? []
            guard units.count == 2 else { throw input.declaration("axisUnits", "one unit for x and one for y are required") }
            for row in input.rows where try row.text("label").allSatisfy(\.isWhitespace) { throw row.issue(.range, "a label must not be blank", "label") }
            let data = try points(input.rows, "x", "y")
            var b = Builder(input, .series)
            func padded(_ title: String, _ values: [Double]) throws -> Axis {
                let low = values.min() ?? 0, high = values.max() ?? 1, pad = (high - low) * 0.08
                return try b.values(title, [low - pad, high + pad])
            }
            b.panel(x: try padded(units[0], data.map(\.x)), y: try padded(units[1], data.map(\.y)))
            coincident(&b, data)
            b.add(.labels(try zip(input.rows, data).map { Layer.Label(text: try $0.text("label"), x: at($1.x), y: at($1.y), role: .nodeLabel) }))
            for (row, p) in zip(input.rows, data) { b.item(row, x: at(p.x), y: at(p.y)) }
            return b.done()
        },
        "indexed-grids/heatmap-records/temporal-heatmap": { input in
            try input.unique("period", "slot")
            _ = try CivilTime(calendar: try input.text("calendar"), timeZone: try input.text("timeZone"))
            let slots = try input.rows.map { try $0.integer("slot") }
            let low = slots.min() ?? 0, high = slots.max() ?? 0
            guard high - low < 1000 else { throw ChartIssue(.limit, "\(high - low + 1) slots; at most 1000 are drawn", path: "/data") }
            return try heatmap(input, rows: try input.names("period"), columns: (low...high).map { input.format.string(Double($0)) }, rowField: "period", columnField: "slot", value: "value",
                               unit: try input.text("unit"), xTitle: try input.text("slotMeaning"), yTitle: try input.text("periodMeaning"),
                               notes: ["Calendar \(try input.text("calendar")), time zone \(try input.text("timeZone"))"])
        },
        "indexed-grids/matrix-of-views/matrix-of-views": { input in
            try input.unique("row", "column")
            guard try input.text("child") == "sparkline" else { throw ChartIssue(.unsupported, "child '\(try input.text("child"))' is not supported; use sparkline", path: "/context/child") }
            let rows = try input.names("row"), names = try input.names("column")
            guard rows.count * names.count <= 64 else { throw ChartIssue(.limit, "\(rows.count * names.count) child charts; at most 64 are composed", path: "/data") }
            let series = try input.rows.map { row -> [Double] in
                let values = (row.values["values"]?.arrayValue ?? []).compactMap(\.numberValue)
                guard values.count == input.rows[0].values["values"]?.arrayValue?.count else { throw row.issue(.incomplete, "every child needs the same number of values", "values") }
                return values
            }
            var b = Builder(input, .facets)
            b.note("Children: sparklines on one common scale")
            b.panelColumns = names.count
            let y = try b.values("", series.flatMap(\.self), count: 3)
            let x = Axis("", .number(lower: 0, upper: Double(max(1, series[0].count - 1))), hidden: true)
            for r in rows {
                for c in names {
                    b.panel("\(r) · \(c)", x: x, y: y)
                    guard let row = try input.rows.first(where: { try $0.text("row") == r && $0.text("column") == c }) else {
                        b.diagnose(.missing, "no child at \(r) · \(c)")
                        continue
                    }
                    let data = series[row.index].enumerated().map { PlanPoint(Double($0), $1) }
                    b.add(.lines([Layer.Line(id: "row\(row.index)", points: data, paint: Paint(.area))]))
                    b.add(.points(markers(data.count == 1 ? data : [data[0], data[data.count - 1]], id: "row\(row.index)")))
                    b.item("\(r), \(c)", "values \(series[row.index].map(b.text).joined(separator: ", "))", x: at(data[data.count - 1].x), y: at(data[data.count - 1].y))
                }
            }
            return b.done()
        },
        "indexed-grids/seat-grid/seat-grid": { input in
            try input.unique("row", "column")
            let aisles = try (input.context["aisles"]?.arrayValue ?? []).map { value -> Int in
                guard let n = value.numberValue, n == n.rounded(), abs(n) < 1e6 else { throw input.declaration("aisles", "aisles are whole column numbers") }
                return Int(n)
            }
            for row in input.rows where aisles.contains(try row.integer("column")) { throw row.issue(.geometry, "a seat must not stand in an aisle", "column") }
            let rows = try input.rows.map { try $0.integer("row") }, columns = try input.rows.map { try $0.integer("column") } + aisles
            var b = Builder(input, .grid)
            let slots = b.series(try input.names("state"), as: .fill)
            b.note("Aisle columns: \(aisles.sorted().map(String.init).joined(separator: ", "))")
            try unitGrid(&b, rows: rows, columns: columns, xTitle: "column", yTitle: "row", labels: true)
            for row in input.rows {
                let slot = slots[try row.text("state")] ?? 0, x = try row.number("column"), y = -(try row.number("row"))
                b.add(.blocks([tile("row\(row.index)", x, y, Paint(.categorical(slot)), key: Builder.key(slot))]))
                b.item(row, x: at(x), y: at(y))
            }
            return b.done()
        },
        "indexed-grids/heatmap-records/correlation-matrix": { input in
            try input.unique("row", "column")
            let names = try input.names("row")
            guard Set(names) == Set(try input.names("column")) else { throw ChartIssue(.incomplete, "rows and columns must name the same variables", path: "/data") }
            var table: [[String]: Double] = [:]
            for row in input.rows { table[[try row.text("row"), try row.text("column")]] = try row.number("correlation") }
            for row in input.rows {
                let a = try row.text("row"), c = try row.text("column"), v = try row.number("correlation")
                if a == c, !near(v, 1) { throw row.issue(.range, "the diagonal must be 1", "correlation") }
                guard let other = table[[c, a]] else { throw row.issue(.incomplete, "the pair \(c) · \(a) is missing", "correlation") }
                guard near(other, v) else { throw row.issue(.reference, "the matrix is not symmetric: \(input.format.string(v)) and \(input.format.string(other))", "correlation") }
            }
            return try heatmap(input, rows: names, columns: names, rowField: "row", columnField: "column", value: "correlation", unit: "correlation", kind: .diverging, limit: 1,
                               labels: input.flag("showCellLabels"), notes: ["Estimator: \(try input.text("estimator")); missing data: \(try input.text("missingData"))"])
        },
    ]

    /// A square cell around whole-number coordinates; rows run downward as negative y.
    static func tile(_ id: String, _ x: Double, _ y: Double, _ paint: Paint, key: String? = nil) -> Layer.Block {
        Layer.Block(id: id, x1: x - 0.46, x2: x + 0.46, y1: y - 0.46, y2: y + 0.46, paint: paint, key: key)
    }

    static func unitGrid(_ b: inout Builder, rows: [Int], columns: [Int], xTitle: String = "", yTitle: String = "", labels: Bool = false) throws {
        guard let r0 = rows.min(), let r1 = rows.max(), let c0 = columns.min(), let c1 = columns.max(), r1 - r0 < 1000, c1 - c0 < 1000 else {
            throw ChartIssue(.limit, "the grid exceeds 1000 rows or columns", path: "/data")
        }
        let format = b.input.format
        var x = Axis(xTitle, .number(lower: Double(c0) - 0.5, upper: Double(c1) + 0.5), hidden: !labels)
        var y = Axis(yTitle, .number(lower: -Double(r1) - 0.5, upper: -Double(r0) + 0.5), hidden: !labels)
        if labels {
            x.ticks = Ticks.integers(c0, c1, format: format)
            y.ticks = Ticks.integers(r0, r1, format: format).map { Tick($0.value == 0 ? 0 : -$0.value, $0.label) }
        }
        b.panel(x: x, y: y, equalUnits: true)
    }
}
