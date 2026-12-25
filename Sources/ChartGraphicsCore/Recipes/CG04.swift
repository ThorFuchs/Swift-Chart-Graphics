// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Categories, samples and observations.
extension Planner {
    static let cg04: [String: Recipe] = [
        "keyed-measures/bar/diverging-bar": { input in
            try input.unique("category")
            let order = try input.list("categoryOrder")
            try input.covers(order, "categoryOrder", field: "category")
            let rows = try ranked(input, order, "input")
            var b = Builder(input, .categorical)
            b.panel(x: try b.values(try input.text("unit"), try rows.map { try $0.number("value") }, zero: true, grid: input.flag("grid")), y: b.categories("", order))
            b.add(.bars(try rows.map { row in
                let v = try row.number("value")
                return Layer.Bar(id: "row\(row.index)", category: try row.text("category"), start: 0, end: v, paint: Paint(.categorical(v < 0 ? 2 : 0)), key: v < 0 ? "\u{2212}" : "+")
            }, horizontal: true))
            if input.flag("showZeroRule") { b.add(zeroRule(.vertical)) }
            b.legend = [LegendEntry(label: "Below zero", paint: Paint(.categorical(2)), swatch: .fill, key: "\u{2212}"), LegendEntry(label: "Above zero", paint: Paint(.categorical(0)), swatch: .fill, key: "+")]
            let zero = try rows.filter { try $0.number("value") == 0 }
            b.diagnose(.invisible, try zero.map { try $0.text("category") }, "zero is neutral and has no bar")
            for row in rows {
                let v = try row.number("value")
                b.item(row, x: at(v), y: category(try row.text("category")), extra: v < 0 ? "below zero" : v > 0 ? "above zero" : "neutral")
            }
            return b.done()
        },
        "keyed-measures/bar/horizontal-stacked-composition": { input in try stackedRows(input, normalized: false) },
        "keyed-measures/bar/horizontal-stacked-proportion": { input in try stackedRows(input, normalized: true) },
        "keyed-measures/bar/stacked-proportion-column": { input in
            let (categories, segments) = try grid(input)
            var b = Builder(input, .categorical)
            let slots = b.series(segments, legend: input.flag("showLegend"), as: .fill)
            b.panel(x: b.categories("", categories), y: percentAxis("share of \(try input.text("unit"))", grid: input.flag("grid"), format: input.format))
            for name in categories {
                let rows = try input.rows.filter { try $0.text("category") == name }
                let parts = try stack(input, rows, order: slots, by: "segment", normalized: true)
                let total = try rows.reduce(0) { $0 + (try $1.number("value")) }
                b.note("\(name): total \(b.text(total)) \(try input.text("unit"))")
                b.add(.bars(parts.filter { $0.end > $0.start }.map { bar($0, category: name) }, horizontal: false))
                for part in parts { b.item(part.row, x: category(name), y: at(part.end), extra: share(b, part)) }
            }
            return b.done()
        },
        "keyed-measures/dot/category-dot": { input in
            try input.unique("category")
            let order = try input.list("categoryOrder")
            try input.covers(order, "categoryOrder", field: "category")
            let radius = try input.points("pointRadius")
            var b = Builder(input, .categorical)
            b.panel(x: try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }, grid: input.flag("grid")), y: b.categories("", order))
            for row in try ranked(input, order, "input") {
                let x = at(try row.number("value")), y = category(try row.text("category"))
                b.add(.points([Layer.Point(id: "row\(row.index)", x: x, y: y, radius: radius, paint: Paint(.area))]))
                b.item(row, x: x, y: y)
            }
            return b.done()
        },
        "keyed-measures/dot/lollipop-comparison": { input in
            try input.unique("category")
            let radius = try input.points("dotRadius")
            var b = Builder(input, .categorical)
            b.panel(x: b.categories("", try input.names("category")),
                    y: try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }, zero: true))
            b.add(.rules(try input.rows.map {
                Layer.Rule(direction: .vertical, at: category(try $0.text("category")), from: 0, to: try $0.number("value"), paint: Paint(.area))
            }))
            b.add(zeroRule())
            b.add(.points(try input.rows.map {
                Layer.Point(id: "row\($0.index)", x: category(try $0.text("category")), y: at(try $0.number("value")), radius: radius, paint: Paint(.area))
            }))
            for row in input.rows { b.item(row, x: category(try row.text("category")), y: at(try row.number("value"))) }
            return b.done()
        },
        "keyed-measures/unit/waffle-composition": { input in
            try input.unique("column", "row")
            let columns = try input.rows.map { try $0.integer("column") }, rows = try input.rows.map { try $0.integer("row") }
            let (width, height) = ((columns.max() ?? 0) + 1, (rows.max() ?? 0) + 1)
            guard width * height == input.rows.count else {
                throw ChartIssue(.incomplete, "\(input.rows.count) cells do not fill the \(width) by \(height) grid", path: "/data")
            }
            var b = Builder(input, .grid)
            let names = try input.names("component")
            let slots = b.series(names, legend: input.flag("showLegend"), as: .fill)
            b.note("Allocation: \(try input.text("allocation")); rounding: \(try input.text("rounding"))")
            b.panel(x: b.frame(-0.5, Double(width) - 0.5), y: b.frame(0.5 - Double(height), 0.5), equalUnits: true)
            for row in input.rows {
                let x = Double(try row.integer("column")), y = 0.0 - Double(try row.integer("row")), slot = slots[try row.text("component")] ?? 0
                b.add(.blocks([Layer.Block(id: "row\(row.index)", x1: x - 0.46, x2: x + 0.46, y1: y - 0.46, y2: y + 0.46,
                                           paint: Paint(.categorical(slot)), outlined: false, key: Builder.key(slot))]))
            }
            for name in names {
                let cells = try input.rows.filter { try $0.text("component") == name }
                b.item(name, "\(cells.count) of \(input.rows.count) cells", x: at(Double(try cells[0].integer("column"))), y: at(0.0 - Double(try cells[0].integer("row"))))
            }
            return b.done()
        },
        "sample-populations/density/overlapping-density-curves": { input in
            try input.unique("series", "x")
            let groups = try input.groups("series")
            let support = try groups[0].rows.map { try $0.number("x") }
            var b = Builder(input, .statistical)
            b.note("Estimator: \(try input.text("method"))")
            let slots = b.series(groups.map(\.name), legend: input.flag("showLegend"), as: .line)
            b.panel(x: try b.values(try input.text("xUnit"), support, grid: false), y: try b.values(try input.text("densityUnit"), try input.rows.map { try $0.number("density") }, zero: true))
            for (name, rows) in groups {
                try input.increasing(rows, "x")
                try needsTwo(rows, "a density curve")
                guard try rows.map({ try $0.number("x") }) == support else {
                    throw rows[0].issue(.incomplete, "every density curve needs the same support", "x")
                }
                let data = try points(rows, "x", "density"), slot = slots[name] ?? 0
                b.add(.areas([Layer.Area(id: name, samples: band(data), paint: Paint(.categorical(slot), opacity: 0.18))]))
                addSeries(&b, name, data, slot: slot, markers: false)
                for row in rows { b.item(row, x: at(try row.number("x")), y: at(try row.number("density"))) }
            }
            return b.done()
        },
        "sample-populations/dot/ordinal-strip-plot": { input in
            let radius = try input.points("dotRadius")
            var b = Builder(input, .statistical)
            let names = try input.names("category")
            b.diagnose(.convention, "categories follow their first appearance in the input")
            b.panel(x: b.categories("", names), y: try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }))
            b.add(.points(try input.rows.map {
                Layer.Point(id: "row\($0.index)", x: category(try $0.text("category")), y: at(try $0.number("value")), radius: radius, paint: Paint(.area, opacity: 0.75))
            }))
            for group in try input.groups("category") {
                coincident(&b, try group.rows.map { PlanPoint(0, try $0.number("value")) }, in: group.name)
            }
            for row in input.rows { b.item(row, x: category(try row.text("category")), y: at(try row.number("value"))) }
            return b.done()
        },
        "sample-populations/estimate-interval/point-interval-estimate": { input in try groupIntervals(input) },
        "sample-populations/histogram/cumulative-distribution": { input in
            try input.increasing(input.rows, "threshold")
            for (a, c) in zip(input.rows, input.rows.dropFirst()) where try c.number("fraction") < a.number("fraction") {
                throw c.issue(.order, "cumulative fractions never decrease", "fraction")
            }
            var b = Builder(input, .statistical)
            let data = try points(input.rows, "threshold", "fraction")
            b.panel(x: try b.values(try input.text("unit"), data.map(\.x), grid: false),
                    y: Axis("fraction at or below", .number(lower: 0, upper: 1), ticks: [0, 0.25, 0.5, 0.75, 1].map { Tick($0, b.text($0)) }, grid: true))
            b.diagnose(.convention, "a fraction holds until the next threshold; nothing is interpolated between thresholds")
            b.add(.lines([Layer.Line(id: "cdf", points: steps(data), paint: Paint(.area))]))
            if input.flag("showMarkers") || data.count == 1 { b.add(.points(markers(data, id: "cdf"))) }
            for row in input.rows { b.item(row, x: at(try row.number("threshold")), y: at(try row.number("fraction"))) }
            return b.done()
        },
        "sample-populations/histogram/prebinned-frequency": { input in
            let edges = try bins(input.rows, "lower", "upper")
            guard edges.count == input.rows.count else { throw input.rows[0].issue(.duplicate, "a bin occurs twice", "lower") }
            var b = Builder(input, .statistical)
            b.note("Bins: \(try input.text("binClosure"))")
            b.panel(x: histogramAxis(b, try input.text("unit"), edges), y: try b.values("count", try input.rows.map { try $0.number("count") }, zero: true, grid: input.flag("grid")))
            b.add(.blocks(try zip(input.rows, edges).map { block("row\($0.index)", $1, 0, try $0.number("count"), Paint(.area)) }))
            b.add(zeroRule())
            for (row, bin) in zip(input.rows, edges) { b.item(row, x: at((bin.0 + bin.1) / 2), y: at(try row.number("count"))) }
            return b.done()
        },
        "sample-populations/model-diagnostic/empirical-theoretical-density": { input in
            try input.increasing(input.rows, "x")
            try needsTwo(input.rows, "a density curve")
            var b = Builder(input, .statistical)
            let slots = b.series([try input.text("estimator"), try input.text("referenceModel")], as: .line)
            guard slots.count == 2 else { throw input.declaration("referenceModel", "the estimator and the reference model need different names") }
            let a = try points(input.rows, "x", "empirical"), c = try points(input.rows, "x", "reference")
            b.panel(x: try b.values("standardized value", a.map(\.x), grid: false), y: try b.values(try input.text("unit"), (a + c).map(\.y), zero: true))
            addSeries(&b, "empirical", a, slot: 0)
            addSeries(&b, "reference", c, slot: 1)
            for row in input.rows { b.item(row, x: at(try row.number("x")), y: at(try row.number("empirical"))) }
            return b.done()
        },
        "sample-populations/dot/stacked-observation-dots": { input in
            if input.isCurrent { return try dotStacks(input) }
            try input.unique("bin", "level")
            let radius = try input.points("dotRadius")
            var b = Builder(input, .statistical)
            let groups = try input.groups("bin")
            for group in groups {
                let levels = try group.rows.map { (row: $0, level: try $0.integer("level")) }.sorted { $0.level < $1.level }
                for (i, entry) in levels.enumerated() where entry.level != i {
                    throw entry.row.issue(.incomplete, "level \(i) of bin '\(group.name)' is missing", "level")
                }
            }
            let top = groups.map(\.rows.count).max() ?? 1
            b.panel(x: b.categories(try input.text("unit"), groups.map(\.name)),
                    y: Axis("observations", .number(lower: 0, upper: Double(top) + 0.5), ticks: Ticks.integers(0, top, limit: 6, format: input.format), grid: true))
            b.add(.points(try input.rows.map {
                Layer.Point(id: "row\($0.index)", x: category(try $0.text("bin")), y: at(Double(try $0.integer("level")) + 0.5), radius: radius, paint: Paint(.area))
            }))
            for group in groups { b.item(group.name, "\(group.rows.count) observation\(group.rows.count == 1 ? "" : "s")", x: category(group.name), y: at(Double(group.rows.count) - 0.5)) }
            return b.done()
        },
        "multivariate-observations/scatter/grouped-scatter": { input in
            var b = Builder(input, .series)
            let encoded = input.flag("symbolEncoding")
            let names = try input.names("group")
            let slots = b.series(names, as: .symbol)
            if !encoded { b.legend = b.legend.map { var e = $0; e.swatch = .symbol(.circle); return e } }
            try scatterPanel(&b, input, grid: true)
            b.add(.points(try input.rows.map {
                let slot = slots[try $0.text("group")] ?? 0
                return Layer.Point(id: "row\($0.index)", x: at(try $0.number("x")), y: at(try $0.number("y")), radius: 3.5,
                                   symbol: encoded ? .categorical(slot) : .circle, paint: Paint(.categorical(slot)))
            }))
            return b.done()
        },
        "multivariate-observations/scatter/proportional-area-bubble": { input in
            let limit = try input.points("maximumRadius")
            let sizes = try input.rows.map { try $0.number("size") }
            let largest = sizes.max() ?? 0
            var b = Builder(input, .series)
            b.note("Area shows \(try input.text("sizeUnit")); the largest circle is \(b.text(largest))")
            try scatterPanel(&b, input, grid: input.flag("grid"))
            // Large circles first, so that small ones stay visible.
            let order = zip(input.rows, sizes).sorted { ($1.1, $0.0.index) < ($0.1, $1.0.index) }
            b.add(.points(try order.filter { $0.1 > 0 }.map { row, size in
                Layer.Point(id: "row\(row.index)", x: at(try row.number("x")), y: at(try row.number("y")), radius: symbolRadius(size, largest, limit),
                            paint: Paint(.area, opacity: 0.6), outlined: true)
            }))
            let zeros = sizes.filter { $0 == 0 }.count
            if zeros > 0 { b.diagnose(.invisible, "\(zeros) observation\(zeros == 1 ? " has" : "s have") size zero and no circle") }
            return b.done()
        },
        "multivariate-observations/scatter/quadrant-reference-scatter": { input in
            let rx = try input.declaredNumber("xReference"), ry = try input.declaredNumber("yReference")
            let radius = try input.points("dotRadius")
            var b = Builder(input, .series)
            let slots = b.series(try input.names("group"), as: .symbol)
            b.note("References: x = \(b.text(rx)), y = \(b.text(ry))")
            b.diagnose(.convention, "a value equal to its reference counts as above it")
            try scatterPanel(&b, input, grid: false, include: PlanPoint(rx, ry)) { row in
                "\(try row.number("x") < rx ? "left" : "right") of x reference, \(try row.number("y") < ry ? "below" : "above") y reference"
            }
            b.add(reference(.vertical, at: rx))
            b.add(reference(.horizontal, at: ry))
            b.add(.points(try input.rows.map {
                let slot = slots[try $0.text("group")] ?? 0
                return Layer.Point(id: "row\($0.index)", x: at(try $0.number("x")), y: at(try $0.number("y")), radius: radius, symbol: .categorical(slot), paint: Paint(.categorical(slot)))
            }))
            return b.done()
        },
        "multivariate-observations/scatter/xy-scatter": { input in
            let radius = try input.points("pointRadius")
            var b = Builder(input, .series)
            try scatterPanel(&b, input, grid: input.flag("grid"))
            b.add(.points(try input.rows.map {
                Layer.Point(id: "row\($0.index)", x: at(try $0.number("x")), y: at(try $0.number("y")), radius: radius, paint: Paint(.area, opacity: 0.8))
            }))
            return b.done()
        },
    ]

    static func share(_ b: Builder, _ part: Part) -> String { "share \(b.text(((part.end - part.start) * 1000).rounded() / 10)) %" }

    static func stackedRows(_ input: Input, normalized: Bool) throws -> ChartPlan {
        try input.unique("category", "component")
        let categories = try input.names("category"), components = try input.names("component")
        let unit = try input.text("unit")
        var b = Builder(input, .categorical)
        if normalized {
            try input.complete(categories, "category", components, "component")
        } else {
            b.diagnose(.missing, try input.missingPairs(categories, "category", components, "component").map { "\($0) · \($1)" }, "component not supplied")
        }
        let slots = b.series(components, legend: input.parameters["showLegend"]?.boolValue ?? true, as: .fill)
        let parts = try input.groups("category").map { try stack(input, $0.rows, order: slots, by: "component", normalized: normalized) }
        b.panel(x: normalized ? percentAxis("share of \(unit)", grid: true, format: input.format) : try b.values(unit, parts.map { $0.last?.end ?? 0 }, zero: true),
                y: b.categories("", categories))
        for (name, parts) in zip(categories, parts) {
            b.add(.bars(parts.filter { $0.end > $0.start }.map { bar($0, category: name) }, horizontal: true))
            let total = try parts.reduce(0) { $0 + (try $1.row.number("value")) }
            if total == 0 { b.diagnose(.invisible, "the total of \(name) is zero") }
            for part in parts { b.item(part.row, x: at(part.end), y: category(name), extra: normalized ? share(b, part) : "total \(b.text(total))") }
        }
        b.add(zeroRule(.vertical))
        return b.done()
    }

    /// Estimates with bounds, one row per name.
    static func intervals(_ input: Input, names: [String], name: (Row) throws -> String, radius: Double, note: String, reference: Double?) throws -> ChartPlan {
        try input.bounds(input.rows, "lower", "estimate", "upper")
        var b = Builder(input, .interval)
        b.note(note)
        let data = try input.rows.flatMap { [try $0.number("lower"), try $0.number("upper")] } + [reference].compactMap(\.self)
        b.panel(x: try b.values(try input.text("unit"), data), y: b.categories("", names))
        if let reference { b.add(Self.reference(.vertical, at: reference)) }
        b.add(.rules(try input.rows.map {
            Layer.Rule(direction: .horizontal, at: category(try name($0)), from: try $0.number("lower"), to: try $0.number("upper"), paint: Paint(.area))
        }))
        b.add(.points(try input.rows.map {
            Layer.Point(id: "row\($0.index)", x: at(try $0.number("estimate")), y: category(try name($0)), radius: radius, paint: Paint(.area))
        }))
        for row in input.rows { b.item(row, x: at(try row.number("estimate")), y: category(try name(row))) }
        return b.done()
    }

    /// Observations at their values, equal ones on each other.
    static func dotStacks(_ input: Input) throws -> ChartPlan {
        let values = try input.rows.map { try $0.number("value") }
        let stacks = Dictionary(grouping: input.rows.indices) { values[$0] }.sorted { $0.key < $1.key }
        let top = stacks.map(\.value.count).max() ?? 1
        // About 250 pt are free for the highest stack.
        let radius = min(try input.points("dotRadius"), 125 / Double(top))
        var b = Builder(input, .statistical)
        b.panel(x: Builder.roomy(try b.values(try input.text("unit"), values, grid: false), below: 0.03, above: 0.03),
                y: Axis("observations", .number(lower: 0, upper: Double(top) + 0.5), ticks: Ticks.integers(0, top, limit: 6, format: input.format), grid: true))
        b.add(.points(stacks.flatMap { value, rows in
            rows.enumerated().map { Layer.Point(id: "row\($1)", x: at(value), y: at(Double($0) + 0.5), radius: radius, paint: Paint(.area)) }
        }))
        b.add(zeroRule())
        for (value, rows) in stacks { b.item(b.exact(value), "\(rows.count) observation\(rows.count == 1 ? "" : "s")", x: at(value), y: at(Double(rows.count) - 0.5)) }
        return b.done()
    }

    static func groupIntervals(_ input: Input) throws -> ChartPlan {
        // The earlier format numbers the groups.
        try input.unique(input.isCurrent ? "group" : "groupID")
        let name = { (row: Row) in input.isCurrent ? try row.text("group") : "Group \(try row.integer("groupID"))" }
        return try intervals(input, names: try input.rows.map(name), name: name, radius: 3.75,
                             note: try level(input) + referenceNote(input), reference: input.context["reference"]?.numberValue)
    }

    static func histogramAxis(_ b: Builder, _ title: String, _ edges: [(Double, Double)]) -> Axis {
        let low = edges.first?.0 ?? 0, high = edges.last?.1 ?? 1
        // The edges themselves, thinned when there are many.
        let all = edges.map(\.0) + [high]
        let step = (all.count + 9) / 10
        return Axis(title, .number(lower: low, upper: high), ticks: stride(from: 0, to: all.count, by: step).map { Tick(all[$0], b.exact(all[$0])) })
    }

    /// Axes, items and coincidence report of a point cloud.
    static func scatterPanel(_ b: inout Builder, _ input: Input, grid: Bool, room: Double = 0.03, include: PlanPoint? = nil, extra: ((Row) throws -> String)? = nil) throws {
        let data = try points(input.rows, "x", "y")
        let all = data + [include].compactMap(\.self)
        // Room for whole symbols beside the outermost ticks.
        b.panel(x: Builder.roomy(try b.values(try input.text("xUnit"), all.map(\.x), grid: grid), below: room, above: room),
                y: Builder.roomy(try b.values(try input.text("yUnit"), all.map(\.y), grid: grid), below: room * 1.6, above: room * 1.6))
        coincident(&b, data)
        for (row, p) in zip(input.rows, data) { b.item(row, x: at(p.x), y: at(p.y), extra: try extra?(row)) }
    }
}
