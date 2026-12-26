// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Category and composition views.
extension Planner {
    static let cg06: [String: Recipe] = [
        "keyed-measures/bar/diverging-stacked-bar": { input in
            try input.unique("category", "component")
            let categories = try input.names("category"), components = try input.names("component"), unit = try input.text("unit")
            var b = Builder(input, .categorical)
            b.diagnose(.missing, try input.missingPairs(categories, "category", components, "component").map { "\($0) · \($1)" }, "component not supplied")
            let slots = b.series(components, as: .fill)
            let parts = try input.groups("category").map { try stack(input, $0.rows, order: slots, by: "component") }
            b.panel(x: try b.values(unit, parts.flatMap { $0.map(\.end) }, zero: true), y: b.categories("", categories))
            for (name, parts) in zip(categories, parts) {
                b.add(.bars(parts.filter { $0.end != $0.start }.map { bar($0, category: name) }, horizontal: true))
                b.diagnose(.invisible, parts.filter { $0.end == $0.start }.map(\.row.identity), "zero has no bar")
                let above = parts.map { max(0, $0.end - $0.start) }.reduce(0, +), below = parts.map { min(0, $0.end - $0.start) }.reduce(0, +)
                for part in parts { b.item(part.row, x: at(part.end), y: category(name), extra: "above zero \(b.text(above)), below zero \(b.text(below))") }
            }
            if input.flag("showZeroRule") { b.add(zeroRule(.vertical)) }
            return b.done()
        },
        "keyed-measures/bar/faceted-category-column": { input in
            try input.unique("panel", "category")
            let categories = try input.names("category")
            var b = Builder(input, .facets)
            let y = try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }, zero: true)
            b.diagnose(.missing, try input.missingPairs(try input.names("panel"), "panel", categories, "category").map { "\($0) · \($1)" }, "no value supplied, position left empty")
            let groups = try input.groups("panel")
            b.panelColumns = columns(groups.count)
            for (name, rows) in groups {
                b.panel(name, x: b.categories("", categories), y: y)
                b.add(.bars(try rows.map { Layer.Bar(id: "row\($0.index)", category: try $0.text("category"), start: 0, end: try $0.number("value"), paint: Paint(.area)) }, horizontal: false))
                b.add(zeroRule())
                for row in rows { b.item(row, x: category(try row.text("category")), y: at(try row.number("value"))) }
            }
            return b.done()
        },
        "keyed-measures/bar/overlapping-category-bars": { input in
            try input.unique("category", "group")
            let categories = try input.names("category"), groups = try input.names("group")
            guard groups.count == 2 else {
                throw ChartIssue(.membership, "\(groups.count) groups; this profile compares exactly two", path: "/data")
            }
            try input.complete(categories, "category", groups, "group")
            let opacity = try input.setting("opacity")
            var b = Builder(input, .categorical)
            let slots = b.series(groups, as: .fill)
            b.note("The bars overlap; they do not add up")
            b.panel(x: b.categories("", categories), y: try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }, zero: true))
            // The first group is wide and lies behind the narrow second one.
            for (slot, group) in groups.enumerated() {
                b.add(.bars(try input.rows.filter { try $0.text("group") == group }.map {
                    Layer.Bar(id: "row\($0.index)", category: try $0.text("category"), start: 0, end: try $0.number("value"),
                              paint: Paint(.categorical(slots[group] ?? 0), opacity: opacity), width: .ratio(slot == 0 ? 0.8 : 0.45), key: Builder.key(slot))
                }, horizontal: false))
            }
            b.legend = b.legend.map { var e = $0; e.paint.opacity = opacity; return e }
            b.add(zeroRule())
            for row in input.rows { b.item(row, x: category(try row.text("category")), y: at(try row.number("value"))) }
            return b.done()
        },
        "keyed-measures/bar/population-pyramid": { input in
            try input.unique("stratum", "side")
            let strata = try input.names("stratum"), unit = try input.text("unit")
            try input.complete(strata, "stratum", ["left", "right"], "side")
            let cohorts = [try input.text("leftCohort"), try input.text("rightCohort")]
            guard cohorts[0] != cohorts[1] else { throw input.declaration("rightCohort", "the cohorts need different names") }
            var b = Builder(input, .categorical)
            _ = b.series(cohorts, as: .fill)
            let largest = try input.rows.map { try $0.number("count") }.max() ?? 0
            let half = Ticks.nice(0, largest, count: 3, format: input.format)
            // Mirrored positions carry the original positive numbers.
            let ticks = half.ticks.reversed().filter { $0.value > 0 }.map { Tick(-$0.value, $0.label) } + half.ticks
            b.panel(x: Axis(unit, .number(lower: -half.upper, upper: half.upper), ticks: ticks, grid: true), y: b.categories("", strata))
            b.add(.bars(try input.rows.map {
                let left = try $0.text("side") == "left", v = try $0.number("count")
                return Layer.Bar(id: "row\($0.index)", category: try $0.text("stratum"), start: 0, end: left ? -v : v, paint: Paint(.categorical(left ? 0 : 1)), key: Builder.key(left ? 0 : 1))
            }, horizontal: true))
            if input.flag("showZeroRule") { b.add(zeroRule(.vertical)) }
            for row in input.rows {
                let left = try row.text("side") == "left", v = try row.number("count")
                b.item("\(try row.text("stratum")), \(cohorts[left ? 0 : 1])", "\(b.text(v)) \(unit)", x: at(left ? -v : v), y: category(try row.text("stratum")))
            }
            return b.done()
        },
        "keyed-measures/bullet/target-bullet": { input in
            try input.unique("category")
            for row in input.rows {
                let limit = try row.number("capacity")
                guard limit > 0 else { throw row.issue(.range, "capacity must be positive", "capacity") }
                for field in ["actual", "target"] where try row.number(field) > limit { throw row.issue(.range, "\(field) exceeds the capacity", field) }
            }
            var b = Builder(input, .categorical)
            let show = input.flag("showCapacity")
            b.panel(x: try b.values(try input.text("unit"), try input.rows.map { row in try row.number(show ? "capacity" : "target") } + input.rows.map { try $0.number("actual") }, zero: true, grid: false),
                    y: b.categories("", try input.names("category")))
            if show {
                b.add(.bars(try input.rows.map { Layer.Bar(id: "capacity\($0.index)", category: try $0.text("category"), start: 0, end: try $0.number("capacity"), paint: Paint(.missing), width: .ratio(0.75)) }, horizontal: true))
                b.legend.append(LegendEntry(label: "Capacity", paint: Paint(.missing), swatch: .fill))
            }
            b.add(.bars(try input.rows.map { Layer.Bar(id: "row\($0.index)", category: try $0.text("category"), start: 0, end: try $0.number("actual"), paint: Paint(.area), width: .ratio(0.35)) }, horizontal: true))
            // The target may cross the bar, so an edge of the background colour separates the two.
            for (id, width, role) in [("halo", 6.0, ColorRole.background), ("target", 3, .label)] {
                b.add(.cells(try input.rows.map { Layer.Cell(id: "\(id)\($0.index)", x: at(try $0.number("target")), y: category(try $0.text("category")), width: .points(width), height: .ratio(0.6), paint: Paint(role)) }))
            }
            b.legend.append(LegendEntry(label: "Actual", paint: Paint(.area), swatch: .fill))
            b.legend.append(LegendEntry(label: "Target", paint: Paint(.label), swatch: .line(Stroke(width: 3))))
            for row in input.rows { b.item(row, x: at(try row.number("actual")), y: category(try row.text("category"))) }
            return b.done()
        },
        "keyed-measures/composition/concentric-ring-composition": { input in
            try input.unique("ring", "category")
            let rings = try input.declaredList("ringOrder"), categories = try input.names("category")
            try input.covers(rings, "ringOrder", field: "ring")
            try input.complete(rings, "ring", categories, "category")
            guard rings.count <= 8 else { throw ChartIssue(.limit, "\(rings.count) rings; at most 8 stay legible", path: "/context/ringOrder") }
            var b = Builder(input, .polar)
            let slots = b.series(categories, legend: input.flag("showLegend"), as: .fill)
            b.note("Rings from inside to outside: \(rings.joined(separator: ", "))")
            b.subject = "Inside to outside: \(rings.joined(separator: ", "))"
            b.note("Angle shows the share within one ring, unit \(try input.text("unit")); the ring's area has no meaning")
            b.panel(x: Builder.blank, y: Builder.blank, equalUnits: true)
            let width = 0.7 / Double(rings.count)
            for (i, ring) in rings.enumerated() {
                let rows = try input.rows.filter { try $0.text("ring") == ring }
                let parts = try stack(input, rows, order: slots, by: "category", normalized: true)
                guard parts.filter({ $0.end > $0.start }).count >= 2 else { throw rows[0].issue(.incomplete, "ring '\(ring)' needs at least two positive parts", "value") }
                let inner = 0.3 + Double(i) * width
                b.add(.sectors(parts.filter { $0.end > $0.start }.map {
                    Layer.Sector(id: "row\($0.row.index)", start: $0.start, end: $0.end, inner: inner, outer: inner + width * 0.94, paint: Paint(.categorical($0.index)), key: Builder.key($0.index))
                }))
                for part in parts {
                    let p = Geometry.polar((part.start + part.end) * 180, (inner + width / 2) / 2)
                    b.item(part.row, x: at(0.5 + p.x), y: at(0.5 + p.y), extra: share(b, part))
                }
            }
            return b.done()
        },
        "keyed-measures/dot/category-range-comparison": { input in
            try input.unique("category", "measure")
            let radius = try input.points("dotRadius")
            var b = Builder(input, .interval)
            let slots = b.series(try input.names("measure"), as: .symbol)
            b.note("The line spans the displayed measures; it is not an uncertainty")
            b.panel(x: Builder.roomy(try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }), below: 0.03, above: 0.03), y: b.categories("", try input.names("category")))
            for (name, rows) in try input.groups("category") {
                guard rows.count >= 2 else { throw rows[0].issue(.incomplete, "'\(name)' needs at least two measures", "measure") }
                let values = try rows.map { try $0.number("value") }
                b.add(.rules([Layer.Rule(direction: .horizontal, at: category(name), from: values.min(), to: values.max(), paint: Paint(.muted))]))
                b.add(.points(try rows.map {
                    let slot = slots[try $0.text("measure")] ?? 0
                    return Layer.Point(id: "row\($0.index)", x: at(try $0.number("value")), y: category(name), radius: radius, symbol: .categorical(slot), paint: Paint(.categorical(slot)))
                }))
                if Set(values).count < values.count { b.diagnose(.coincident, "measures of \(name) share a value") }
                for row in rows { b.item(row, x: at(try row.number("value")), y: category(name)) }
            }
            return b.done()
        },
        "keyed-measures/marimekko/marimekko": { input in
            try input.unique("group", "component")
            let groups = try input.groups("group")
            var x = 0.0
            var spans: [(String, Double, Double)] = []
            for (name, rows) in groups {
                let x1 = try rows[0].number("x1"), x2 = try rows[0].number("x2")
                if let odd = try rows.first(where: { try $0.number("x1") != x1 || $0.number("x2") != x2 }) { throw odd.issue(.geometry, "all parts of '\(name)' need the same width", "x2") }
                guard near(x1, x), x2 > x1 else { throw rows[0].issue(.geometry, "columns must follow each other from 0 without gaps", "x1") }
                x = x2
                var y = 0.0
                for row in try rows.sorted(by: { try $0.number("y1") < $1.number("y1") }) {
                    guard near(try row.number("y1"), y), try row.number("y2") >= row.number("y1") else { throw row.issue(.geometry, "parts must partition the column from 0 to 1", "y1") }
                    y = try row.number("y2")
                }
                guard near(y, 1) else { throw rows[0].issue(.sum, "the parts of '\(name)' end at \(input.format.string(y)), not 1", "y2") }
                spans.append((name, x1, x2))
            }
            guard near(x, 1) else { throw ChartIssue(.sum, "the column widths end at \(input.format.string(x)), not 1", path: "/data") }
            var b = Builder(input, .grid)
            let slots = b.series(try input.names("component"), legend: input.flag("showLegend"), as: .fill)
            b.note("Width shows the group's share of all \(try input.text("unit")); height shows the share within the group")
            b.panel(x: Axis("", .number(lower: 0, upper: 1), ticks: spans.map { Tick(($0.1 + $0.2) / 2, "\($0.0) \(b.text((($0.2 - $0.1) * 1000).rounded() / 10)) %") }),
                    y: percentAxis("share within group", grid: false, format: input.format))
            b.diagnose(.invisible, try input.rows.filter { try $0.number("y1") == $0.number("y2") }.map(\.identity), "zero has no field")
            b.add(.blocks(try input.rows.filter { try $0.number("y1") < $0.number("y2") }.map {
                let slot = slots[try $0.text("component")] ?? 0
                return Layer.Block(id: "row\($0.index)", x1: try $0.number("x1"), x2: try $0.number("x2"), y1: try $0.number("y1"), y2: try $0.number("y2"), paint: Paint(.categorical(slot)), key: Builder.key(slot))
            }))
            for row in input.rows {
                b.item(row, x: at((try row.number("x1") + row.number("x2")) / 2), y: at((try row.number("y1") + row.number("y2")) / 2),
                       extra: "share of all \(b.text(((try row.number("x2") - row.number("x1")) * (try row.number("y2") - row.number("y1")) * 1000).rounded() / 10)) %")
            }
            return b.done()
        },
        "keyed-measures/seat-layout/semicircular-seat-map": { input in
            try input.unique("seat")
            try input.unique("x", "y")
            let data = try points(input.rows, "x", "y")
            if let i = data.firstIndex(where: { $0.y < 0 }) { throw input.rows[i].issue(.geometry, "seats of a semicircle lie on or above the baseline", "y") }
            let gap = nearest(data) ?? 0.4
            let reach = data.map { ($0.x * $0.x + $0.y * $0.y).squareRoot() }.max() ?? 1
            guard gap > reach * 1e-3 else { throw ChartIssue(.geometry, "two seats are too close to draw without overlap", path: "/data") }
            let radius = min(gap * 0.44, reach * 0.12)
            var b = Builder(input, .preparedGeometry)
            let slots = b.series(try input.names("group"), as: .fill)
            b.note("Layout: \(try input.text("layout")); order: \(try input.text("ordering"))")
            b.panel(x: b.frame(-(reach + radius), reach + radius), y: b.frame(-radius * 1.5, reach + radius), equalUnits: true)
            for (row, p) in zip(input.rows, data) {
                let slot = slots[try row.text("group")] ?? 0
                b.add(.shapes([Layer.Shape(id: "row\(row.index)", steps: Geometry.circle(p, radius), fill: Paint(.categorical(slot)), key: Builder.key(slot))]))
                if !input.isCurrent { b.item(row, x: at(p.x), y: at(p.y)) }
            }
            if input.isCurrent {
                for (name, rows) in try input.groups("group") {
                    let seats = rows.map { data[$0.index] }, middle = seats[seats.count / 2]
                    b.item(name, "\(rows.count) \(try input.text("unit"))", x: at(middle.x), y: at(middle.y))
                }
                return b.done()
            }
            for (name, rows) in try input.groups("group") { b.note("\(name): \(rows.count) \(try input.text("unit"))\(rows.count == 1 ? "" : "s")") }
            return b.done()
        },
        "keyed-measures/unit/isotype-unit": { input in
            if input.isCurrent { return try symbols(input) }
            try input.unique("category", "position")
            let radius = try input.points("glyphSize") / 2
            let groups = try input.groups("category")
            for (name, rows) in groups {
                for (i, row) in try rows.sorted(by: { try $0.number("position") < $1.number("position") }).enumerated() where try row.integer("position") != i {
                    throw row.issue(.incomplete, "position \(i) of '\(name)' is missing", "position")
                }
            }
            let most = groups.map(\.rows.count).max() ?? 1
            var b = Builder(input, .categorical)
            b.note("Each symbol is \(try input.text("unitPerGlyph"))")
            b.panel(x: Axis("symbols", .number(lower: 0, upper: Double(most)), ticks: Ticks.integers(0, most, format: input.format)), y: b.categories("", groups.map(\.name)))
            for (name, rows) in groups {
                b.add(.points(try rows.map { Layer.Point(id: "row\($0.index)", x: at(Double(try $0.integer("position")) + 0.5), y: category(name), radius: radius, symbol: .square, paint: Paint(.area)) }))
                b.item(name, "\(rows.count) × \(try input.text("unitPerGlyph"))", x: at(Double(rows.count) - 0.5), y: category(name))
            }
            return b.done()
        },
        "keyed-measures/unit-subset/count-proportion-unit-strip": { input in
            try input.unique("group")
            for row in input.rows where try row.integer("positive") > row.integer("total") { throw row.issue(.range, "positive must not exceed total", "positive") }
            let total = try input.rows.reduce(0) { $0 + (try $1.integer("total")) }, dots = try input.rows.reduce(0) { $0 + (try $1.integer("positive")) }
            guard dots <= 5000 else { throw ChartIssue(.limit, "\(dots) dots exceed the budget of 5000", path: "/data") }
            var b = Builder(input, .categorical)
            b.note("Width shows all \(try input.text("unit")); each dot is one of the \(try input.text("subsetDefinition"))")
            b.note("Dot placement: \(try input.text("placement"))")
            b.subject = try input.text("subsetDefinition")
            // About twice as many slots across as down.
            let lines = max(1, Int((Double(total) / 2).squareRoot().rounded()))
            var x = 0.0
            var ticks: [Tick] = [], blocks: [Layer.Block] = [], marks: [Layer.Point] = []
            var anchors: [(Row, Double)] = []
            for row in input.rows {
                let count = try row.integer("total"), hits = try row.integer("positive"), columns = (count + lines - 1) / lines
                let cell = Double(count) / Double(columns)
                blocks.append(Layer.Block(id: "group\(row.index)", x1: x, x2: x + Double(count), y1: 0, y2: 1, paint: Paint(.missing)))
                for i in 0..<hits {
                    marks.append(Layer.Point(id: "row\(row.index)#\(i)", x: at(x + (Double(i / lines) + 0.5) * cell), y: at(1 - (Double(i % lines) + 0.5) / Double(lines)),
                                             radius: total <= 200 ? 3.5 : 1.5, paint: Paint(.area)))
                }
                ticks.append(Tick(x + Double(count) / 2, "\(try row.text("group"))\n\(hits)/\(count)"))
                anchors.append((row, x + Double(count) / 2))
                x += Double(count)
            }
            b.panel(x: Axis("", .number(lower: 0, upper: x), ticks: ticks), y: Builder.blank)
            b.add(.blocks(blocks))
            b.add(.points(marks))
            for (row, x) in anchors {
                b.item(row, x: at(x), y: at(0.5), extra: "share \(b.text((try row.number("positive") / row.number("total") * 1000).rounded() / 10)) %")
            }
            return b.done()
        },
    ]

    /// Rows of equal symbols, each for the same amount.
    static func symbols(_ input: Input) throws -> ChartPlan {
        try input.unique("category")
        let forms: [String: PlanSymbol] = ["circle": .circle, "square": .square, "triangle": .triangle, "diamond": .diamond]
        let symbol = forms[input.title("symbol")] ?? .square, unit = try input.text("unit"), each = input.context["perSymbol"]?.numberValue ?? 1
        let counts = try input.rows.map { row -> Int in
            let amount = try row.number("value") / each
            guard amount <= 2000 else { throw row.issue(.limit, "more than 2000 symbols", "value") }
            guard near(amount, amount.rounded(), scale: amount) else { throw row.issue(.range, "the value is not a whole number of symbols of \(input.format.string(each))", "value") }
            return Int(amount.rounded())
        }
        let all = counts.reduce(0, +)
        guard all <= 2000 else { throw ChartIssue(.limit, "\(all) symbols exceed the limit of 2000", path: "/data") }
        let most = max(1, counts.max() ?? 1), names = try input.names("category")
        // About 500 pt are free for the longest row.
        let radius = min(try input.points("glyphSize") / 2, 225 / Double(most))
        var b = Builder(input, .categorical)
        b.note(each == 1 ? "Each symbol is one of the \(unit)" : "Each symbol is \(b.exact(each)) \(unit)")
        let ticks = Ticks.integers(0, most, format: input.format).map { Tick($0.value, b.text($0.value * each)) }
        b.panel(x: Axis(unit, .number(lower: 0, upper: Double(most)), ticks: ticks), y: b.categories("", names))
        for (name, (row, count)) in zip(names, zip(input.rows, counts)) {
            b.add(.points((0..<count).map { Layer.Point(id: "row\(row.index)#\($0)", x: at(Double($0) + 0.5), y: category(name), radius: radius, symbol: symbol, paint: Paint(.area)) }))
            b.item(row, x: at(max(0.5, Double(count) - 0.5)), y: category(name))
        }
        b.diagnose(.invisible, zip(names, counts).filter { $1 == 0 }.map(\.0), "zero has no symbol")
        return b.done()
    }

    /// Panel columns for a compact grid.
    static func columns(_ count: Int) -> Int { count <= 3 ? count : Int(Double(count).squareRoot().rounded(.up)) }

    /// Smallest distance between two points, by a sweep over x.
    static func nearest(_ points: [PlanPoint]) -> Double? {
        let sorted = points.sorted { $0.x < $1.x }
        var best = Double.infinity
        for i in sorted.indices {
            for j in sorted.index(after: i)..<max(sorted.count, i + 1) {
                let dx = sorted[j].x - sorted[i].x, dy = sorted[j].y - sorted[i].y
                if dx >= best { break }
                best = min(best, (dx * dx + dy * dy).squareRoot())
            }
        }
        return best.isFinite ? best : nil
    }
}
