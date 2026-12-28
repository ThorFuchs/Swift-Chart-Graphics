// SPDX-License-Identifier: Apache-2.0

/// Pilot: bars, stacks, shares, area, line and heatmap.
extension Planner {
    static let cg03: [String: Recipe] = [
        "keyed-measures/bar/vertical-category-column": { input in
            try input.unique("category")
            let order = try input.list("categoryOrder")
            try input.covers(order, "categoryOrder", field: "category")
            let rows = try ranked(input, order, input.choice("order"))
            return try simpleBars(input, rows, horizontal: false)
        },
        "keyed-measures/bar/horizontal-ranked-bar": { input in
            try input.unique("category")
            let order = try input.list("categoryOrder")
            try input.covers(order, "categoryOrder", field: "category")
            return try simpleBars(input, try ranked(input, order, input.choice("order")), horizontal: true)
        },
        "keyed-measures/bar/grouped-column": { input in
            let (categories, segments) = try grid(input)
            var b = Builder(input, .categorical)
            let slots = b.series(segments, legend: input.flag("showLegend"), as: .fill)
            let horizontal = input.choice("orientation") == "horizontal"
            let bands = b.categories("", categories)
            let amounts = try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }, zero: true, grid: input.flag("grid"))
            b.panel(x: horizontal ? amounts : bands, y: horizontal ? bands : amounts)
            // Swift Charts places subgroups in the order in which they occur.
            let rows = try input.rows.map { (row: $0, slot: slots[try $0.text("segment")] ?? 0) }.sorted { ($0.slot, $0.row.index) < ($1.slot, $1.row.index) }
            b.add(.bars(try rows.map { row, slot in
                Layer.Bar(id: "row\(row.index)", category: try row.text("category"), start: 0, end: try row.number("value"),
                          paint: Paint(.categorical(slot)), dodge: try row.text("segment"), width: .ratio(0.9), key: Builder.key(slot))
            }, horizontal: horizontal))
            b.add(zeroRule(horizontal ? .vertical : .horizontal))
            for row in input.rows {
                let name = category(try row.text("category")), value = at(try row.number("value"))
                b.item(row, x: horizontal ? value : name, y: horizontal ? name : value)
            }
            return b.done()
        },
        "keyed-measures/bar/stacked-absolute-column": { input in
            let (categories, segments) = try grid(input)
            var b = Builder(input, .categorical)
            let slots = b.series(segments, legend: input.flag("showLegend"), as: .fill)
            let parts = try categories.map { name in try stack(input, input.rows.filter { try $0.text("category") == name }, order: slots, by: "segment") }
            b.panel(x: b.categories("", categories),
                    y: try b.values(try input.text("unit"), parts.map { $0.last?.end ?? 0 }, zero: true, grid: input.flag("grid")))
            b.add(.bars(zip(categories, parts).flatMap { name, parts in parts.filter { $0.end > $0.start }.map { bar($0, category: name) } }, horizontal: false))
            b.add(zeroRule())
            for (name, parts) in zip(categories, parts) {
                let total = parts.last?.end ?? 0
                if total == 0 { b.diagnose(.invisible, "the total of \(name) is zero") }
                for part in parts { b.item(part.row, x: category(name), y: at(part.end), extra: "total \(b.text(total))") }
            }
            return b.done()
        },
        "keyed-measures/composition/radial-part-to-whole": { input in
            try input.unique("category")
            let values = try input.rows.map { try $0.number("value") }
            let total = try input.finite(values.reduce(0, +), "the total")
            guard total > 0 else { throw ChartIssue(.sum, "a whole needs a positive total", path: "/data") }
            guard values.filter({ $0 > 0 }).count >= 2 else {
                throw ChartIssue(.incomplete, "a composition needs at least two positive parts", path: "/data")
            }
            var b = Builder(input, .polar)
            b.note("Total \(b.text(total)) \(try input.text("unit")), \(try input.text("order"))")
            b.panel(x: Builder.blank, y: Builder.blank, equalUnits: true)
            let names = try input.names("category")
            _ = b.series(names, legend: input.flag("showLegend"), as: .fill)
            let hole = try input.setting("innerRadius")
            var sum = 0.0
            var sectors: [Layer.Sector] = []
            for (i, row) in input.rows.enumerated() {
                let start = sum / total
                sum += values[i]
                let middle = Geometry.polar((start + sum / total) * 180, 0.25 + hole / 4)
                let end = i == input.rows.count - 1 ? 1 : sum / total
                if values[i] > 0, end <= start { b.diagnose(.invisible, "\(names[i]) is too small for a sector") }
                if end > start, values[i] > 0 {
                    sectors.append(Layer.Sector(id: "row\(i)", start: start, end: end,
                                                inner: hole, outer: 1, paint: Paint(.categorical(i)), key: Builder.key(i)))
                }
                b.item(row, x: at(0.5 + middle.x), y: at(0.5 + middle.y), extra: "\(b.text((values[i] / total * 1000).rounded() / 10)) %")
            }
            b.diagnose(.invisible, zip(names, values).filter { $1 == 0 }.map(\.0), "a zero part has no sector")
            b.add(.sectors(sectors))
            return b.done()
        },
        "indexed-series/area/zero-baseline-area": { input in
            try input.increasing(input.rows, "x")
            return try curve(input, x: "x", y: "y", xTitle: try input.text("xUnit"), yTitle: try input.text("yUnit"), filled: true)
        },
        "indexed-series/line/numeric-multiseries-line": { input in
            let order = try input.list("seriesOrder")
            try input.covers(order, "seriesOrder", field: "series")
            try input.unique("series", "x")
            var b = Builder(input, .series)
            let slots = b.series(order, legend: input.flag("showLegend"), as: .line)
            b.panel(x: try b.values(try input.text("xUnit"), try input.rows.map { try $0.number("x") }, grid: false),
                    y: try b.values(try input.text("yUnit"), try input.rows.map { try $0.number("y") }, grid: input.flag("grid")))
            for (name, rows) in try input.groups("series") {
                try input.increasing(rows, "x")
                guard rows.count >= 2 else { throw rows[0].issue(.incomplete, "a series needs at least two observations", "series") }
                addSeries(&b, name, try points(rows, "x", "y"), slot: slots[name] ?? 0)
                for row in rows { b.item(row, x: at(try row.number("x")), y: at(try row.number("y"))) }
            }
            let grids = Set(try input.groups("series").map { try $0.rows.map { try $0.number("x") } })
            if grids.count > 1 { b.diagnose(.comparability, "the series have different coordinates; nothing is resampled") }
            return b.done()
        },
        "indexed-grids/heatmap-records/categorical-heatmap": { input in
            try input.unique("row", "column")
            let rows = try input.names("row"), columns = try input.names("column")
            return try heatmap(input, rows: rows, columns: columns, rowField: "row", columnField: "column", value: "value",
                               unit: try input.text("unit"))
        },
    ]

    // MARK: Shared by the bar profiles

    static func ranked(_ input: Input, _ order: [String], _ mode: String) throws -> [Row] {
        let position = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        let last = input.others.flatMap { $0.role == "category" ? position[$0.label] : nil }
        // Ties keep the declared order. What stands for several small ones comes last, whatever its value.
        return try input.rows.map { (row: $0, place: position[try $0.text("category")] ?? 0, value: try $0.number("value")) }.sorted { a, b in
            switch mode {
            case _ where (a.place == last) != (b.place == last): b.place == last
            case "ascending" where a.value != b.value: a.value < b.value
            case "descending" where a.value != b.value: a.value > b.value
            default: a.place < b.place
            }
        }.map(\.row)
    }

    static func simpleBars(_ input: Input, _ rows: [Row], horizontal: Bool) throws -> ChartPlan {
        var b = Builder(input, .categorical)
        let names = try rows.map { try $0.text("category") }
        let values = try b.values(try input.text("unit"), try rows.map { try $0.number("value") }, zero: true, grid: input.flag("grid"))
        b.panel(x: horizontal ? values : b.categories("", names), y: horizontal ? b.categories("", names) : values)
        b.add(.bars(try rows.map {
            Layer.Bar(id: "row\($0.index)", category: try $0.text("category"), start: 0, end: try $0.number("value"), paint: Paint(.area))
        }, horizontal: horizontal))
        if input.flag("showZeroRule") { b.add(zeroRule(horizontal ? .vertical : .horizontal)) }
        for row in rows {
            let name = category(try row.text("category")), value = at(try row.number("value"))
            b.item(row, x: horizontal ? value : name, y: horizontal ? name : value)
        }
        return b.done()
    }

    /// Declared category by segment table without gaps or repeats.
    static func grid(_ input: Input) throws -> (categories: [String], segments: [String]) {
        try input.unique("category", "segment")
        let categories = try input.list("categoryOrder"), segments = try input.list("segmentOrder")
        try input.covers(categories, "categoryOrder", field: "category")
        try input.covers(segments, "segmentOrder", field: "segment")
        try input.complete(categories, "category", segments, "segment")
        return (categories, segments)
    }

    // MARK: Shared by the series profiles

    static func addSeries(_ b: inout Builder, _ name: String, _ points: [PlanPoint], slot: Int, markers show: Bool = true, dashed: Bool = true) {
        b.add(.lines([Layer.Line(id: name, points: points, paint: Paint(.categorical(slot)), stroke: dashed ? .categorical(slot) : .theme)]))
        if show || points.count == 1 {
            b.add(.points(markers(points, id: name, symbol: .categorical(slot), role: .categorical(slot))))
        }
    }

    static func curve(_ input: Input, x: String, y: String, xTitle: String, yTitle: String, filled: Bool) throws -> ChartPlan {
        if input.rows.contains(where: { $0.optional(y) == nil }) { return try gapped(input, filled: filled) }
        var b = Builder(input, .series)
        let data = try points(input.rows, x, y)
        let stepped = input.choice("curve") == "step"
        if stepped { b.note("Each value holds until the next coordinate") }
        let path = stepped ? steps(data) : data
        b.panel(x: try b.values(xTitle, data.map(\.x), grid: false),
                y: try b.values(yTitle, data.map(\.y), zero: filled, grid: input.flag("grid")))
        if filled {
            b.add(.areas([Layer.Area(id: "area", samples: band(path), paint: Paint(.area, opacity: 0.3))]))
        }
        b.add(.lines([Layer.Line(id: "line", points: path, paint: Paint(.area))]))
        if data.count <= 60 { b.add(.points(markers(data, id: "line"))) }
        if filled { b.add(zeroRule()) }
        for (row, point) in zip(input.rows, data) { b.item(row, x: at(point.x), y: at(point.y)) }
        if input.choice("orientation") == "vertical" { b.turnDown() }
        return b.done()
    }

    // MARK: Shared by the grid profiles

    static func heatmap(_ input: Input, rows: [String], columns: [String], rowField: String, columnField: String, value: String,
                        unit: String, xTitle: String = "", yTitle: String = "", kind: ColorScale.Kind = .sequential,
                        limit: Double? = nil, labels: Bool = false, notes: [String] = []) throws -> ChartPlan {
        var b = Builder(input, .grid)
        notes.forEach { b.note($0) }
        func name(_ row: Row, _ field: String) throws -> String {
            try row.values[field]?.stringValue ?? input.format.exact(row.number(field))
        }
        let used = Set(try input.rows.map { [try name($0, rowField), try name($0, columnField)] })
        let gaps = rows.flatMap { r in columns.compactMap { used.contains([r, $0]) ? nil : (r, $0) } }
        let scale = try b.scale(kind, unit, try input.rows.map { try $0.number(value) }, legend: input.parameters["showLegend"]?.boolValue ?? true, limit: limit)
        b.panel(x: b.categories(xTitle, columns), y: b.categories(yTitle, rows))
        b.add(.cells(try input.rows.map {
            Layer.Cell(id: "row\($0.index)", x: category(try name($0, columnField)), y: category(try name($0, rowField)), paint: Paint(scale.role(try $0.number(value))))
        }))
        absentCells(&b, gaps)
        if labels {
            b.add(.labels(try input.rows.map {
                let v = try $0.number(value)
                return Layer.Label(text: b.exact(v), x: category(try name($0, columnField)), y: category(try name($0, rowField)), paint: Paint(.contrast(on: scale.role(v))))
            }))
        }
        for row in input.rows { b.item(row, x: category(try name(row, columnField)), y: category(try name(row, rowField))) }
        return b.done()
    }
}
