// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Series, bands, grids and sampled curves.
extension Planner {
    static let cg05: [String: Recipe] = [
        "indexed-series/area/overlapping-area-series": { input in
            try input.unique("series", "x")
            let opacity = try input.setting("opacity")
            var b = Builder(input, .series)
            let groups = try input.groups("series")
            let slots = b.series(groups.map(\.name), as: .line)
            b.note("The areas overlap; they do not add up")
            b.panel(x: try b.values("", try input.rows.map { try $0.number("x") }, grid: false),
                    y: try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }, zero: true))
            for (name, rows) in groups {
                try input.increasing(rows, "x")
                try needsTwo(rows, "an area")
                let slot = slots[name] ?? 0, data = try points(rows, "x", "value")
                b.add(.areas([Layer.Area(id: name, samples: band(data), paint: Paint(.categorical(slot), opacity: opacity))]))
                addSeries(&b, name, data, slot: slot, markers: false)
                for row in rows { b.item(row, x: at(try row.number("x")), y: at(try row.number("value"))) }
            }
            b.add(zeroRule())
            return b.done()
        },
        "indexed-series/area/stacked-absolute-area": { input in try stackedArea(input, .absolute) },
        "indexed-series/area/stacked-proportion-area": { input in try stackedArea(input, .share) },
        "indexed-series/bar/ordinal-period-column": { input in
            try input.unique("period")
            let order = try input.declaredList("periodOrder")
            try input.covers(order, "periodOrder", field: "period")
            var b = Builder(input, .categorical)
            b.note("Equal widths stand for \(try input.text("periodMeaning")), not for elapsed time")
            b.panel(x: b.categories("", order), y: try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }, zero: true))
            for name in order {
                guard let row = try input.rows.first(where: { try $0.text("period") == name }) else { continue }
                let v = try row.number("value")
                b.add(.bars([Layer.Bar(id: "row\(row.index)", category: name, start: 0, end: v, paint: Paint(.area))], horizontal: false))
                b.item(row, x: category(name), y: at(v))
            }
            if input.flag("showZeroRule") { b.add(zeroRule()) }
            return b.done()
        },
        "indexed-series/difference/interval-range-series": { input in
            try input.increasing(input.rows, "x")
            try input.bounds(input.rows, "lower", "upper")
            var b = Builder(input, .interval)
            b.panel(x: try b.values("", try input.rows.map { try $0.number("x") }, grid: false),
                    y: try b.values(try input.text("unit"), try input.rows.flatMap { [try $0.number("lower"), try $0.number("upper")] }))
            b.note("Only the bounds are given; no centre is drawn")
            try addBand(&b, input.rows, opacity: 0.35)
            // The observed positions, also when there is only one.
            b.add(.rules(try input.rows.map {
                Layer.Rule(direction: .vertical, at: at(try $0.number("x")), from: try $0.number("lower"), to: try $0.number("upper"), paint: Paint(.area))
            }))
            for row in input.rows { b.item(row, x: at(try row.number("x")), y: at(try row.number("upper"))) }
            return b.done()
        },
        "indexed-series/difference/line-with-band": { input in
            try centerWithBand(input, center: "center", note: "Band: \(try input.text("bandMeaning"))", opacity: try input.setting("bandOpacity"))
        },
        "indexed-series/index/relative-index-line": { input in
            try input.unique("series", "x")
            let base = try input.declaredNumber("baseCoordinate")
            var b = Builder(input, .series)
            let groups = try input.groups("series")
            let slots = b.series(groups.map(\.name), as: .line)
            b.note("Index 1 is the value at \(b.text(base))")
            b.panel(x: try b.values("", try input.rows.map { try $0.number("x") }, grid: false),
                    y: try b.values(try input.text("unit"), try input.rows.map { try $0.number("index") } + [1]))
            if input.flag("showBaseline") { b.add(reference(.horizontal, at: 1)) }
            for (name, rows) in groups {
                try input.increasing(rows, "x")
                guard let start = try rows.first(where: { try $0.number("x") == base }) else {
                    throw rows[0].issue(.reference, "series '\(name)' has no value at the base coordinate \(b.text(base))", "x")
                }
                guard near(try start.number("index"), 1) else { throw start.issue(.reference, "the index at the base coordinate must be 1", "index") }
                addSeries(&b, name, try points(rows, "x", "index"), slot: slots[name] ?? 0)
                for row in rows {
                    let change = (try row.number("index") - 1) * 100
                    b.item(row, x: at(try row.number("x")), y: at(try row.number("index")), extra: "change \(input.format.signed((change * 10).rounded() / 10)) %")
                }
            }
            return b.done()
        },
        "indexed-series/line/numeric-line": { input in
            try input.increasing(input.rows, "x")
            return try curve(input, x: "x", y: "y", xTitle: try input.text("xUnit"), yTitle: try input.text("yUnit"), filled: false)
        },
        "indexed-series/line/residual-over-time": { input in
            try input.increasing(input.rows, "x")
            var b = Builder(input, .series)
            b.note("Residual = observed − fitted; model: \(try input.text("model"))")
            let data = try input.rows.map { PlanPoint(try $0.number("x"), try input.finite(try $0.number("observed") - $0.number("fitted"), "the residual")) }
            b.panel(x: try b.values("", data.map(\.x), grid: false), y: try b.values("residual, \(try input.text("unit"))", data.map(\.y), zero: true))
            b.add(.rules(data.map { Layer.Rule(direction: .vertical, at: at($0.x), from: 0, to: $0.y, paint: Paint(.muted), stroke: .hairline) }))
            b.add(.lines([Layer.Line(id: "residual", points: data, paint: Paint(.area))]))
            b.add(zeroRule())
            b.add(.points(markers(data, id: "residual", radius: 3)))
            for (row, p) in zip(input.rows, data) { b.item(row, x: at(p.x), y: at(p.y), extra: "residual \(input.format.signed(p.y))") }
            return b.done()
        },
        "indexed-series/line/series-with-reference": { input in
            try input.increasing(input.rows, "x")
            let show = input.flag("showReference"), method = try input.text("referenceMethod")
            var b = Builder(input, .series)
            let slots = b.series(show ? ["Actual", "Reference: \(method)"] : ["Actual"], as: .line)
            if !show { b.note("Reference not drawn: \(method)") }
            let actual = try points(input.rows, "x", "actual"), target = try points(input.rows, "x", "reference")
            b.panel(x: try b.values("", actual.map(\.x), grid: false), y: try b.values(try input.text("unit"), (show ? actual + target : actual).map(\.y)))
            if show { addSeries(&b, "reference", target, slot: slots.count - 1, markers: false) }
            addSeries(&b, "actual", actual, slot: 0)
            for (row, p) in zip(input.rows, actual) { b.item(row, x: at(p.x), y: at(p.y)) }
            return b.done()
        },
        "indexed-grids/heatmap-records/diverging-value-stripes": { input in
            try input.unique("period")
            var b = Builder(input, .grid)
            let unit = try input.text("unit")
            b.note("Zero is \(try input.text("reference"))")
            let scale = try b.scale(.diverging, unit, try input.rows.map { try $0.number("anomaly") }, legend: input.flag("showLegend"))
            let count = input.rows.count, step = (count + 9) / 10
            b.panel(x: Axis("", .number(lower: 0, upper: Double(count)),
                            ticks: try stride(from: 0, to: count, by: step).map { Tick(Double($0) + 0.5, try input.rows[$0].text("period")) }),
                    y: Builder.blank)
            b.add(.blocks(try input.rows.map {
                Layer.Block(id: "row\($0.index)", x1: Double($0.index), x2: Double($0.index + 1), y1: 0, y2: 1, paint: Paint(scale.role(try $0.number("anomaly"))), outlined: false)
            }))
            for row in input.rows { b.item(row, x: at(Double(row.index) + 0.5), y: at(0.5)) }
            return b.done()
        },
        "indexed-series/bar/temporal-period-column": { input in
            let time = try CivilTime(calendar: try input.text("calendar"), timeZone: try input.text("timeZone"))
            let spans = try dates(input, time)
            for (i, pair) in zip(spans, spans.dropFirst()).enumerated() where pair.1.start < pair.0.end {
                throw input.rows[i + 1].issue(.order, "periods must be sorted and must not overlap", "start")
            }
            let mirrored = input.flag("mirrored")
            if mirrored, let row = try input.rows.first(where: { try $0.number("value") < 0 }) {
                throw row.issue(.range, "a mirrored column cannot show a value below zero", "value")
            }
            var b = Builder(input, .series)
            b.note("Width is elapsed time in \(try input.text("timeZone"))")
            guard let low = spans.map(\.from).min(), let high = spans.map(\.to).max() else { throw ChartIssue(.incomplete, "no period", path: "/data") }
            if mirrored { b.note("Each column shows its value above and below the middle") }
            var amounts = try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }, zero: true, count: mirrored ? 3 : 5)
            if mirrored, case .number(_, let upper) = amounts.scale {
                // The lower half carries the original positive numbers.
                amounts.scale = .number(lower: -upper, upper: upper)
                amounts.ticks = amounts.ticks.reversed().filter { $0.value > 0 }.map { Tick(-$0.value, $0.label) } + amounts.ticks
            }
            b.panel(x: Axis("", .number(lower: spans[0].start, upper: spans[spans.count - 1].end), ticks: try time.ticks(low, high), role: .dayLabel),
                    y: amounts)
            b.add(.blocks(try zip(input.rows, spans).map {
                let v = try $0.number("value")
                return Layer.Block(id: "row\($0.index)", x1: $1.start, x2: $1.end, y1: mirrored ? -v : min(0, v), y2: max(0, v), paint: Paint(.area))
            }))
            if input.flag("showZeroRule") { b.add(zeroRule()) }
            for (row, span) in zip(input.rows, spans) {
                b.item(row, x: at((span.start + span.end) / 2), y: at(try row.number("value")), extra: "\(b.text(((span.end - span.start) * 1000).rounded() / 1000)) days")
            }
            return b.done()
        },
        "indexed-grids/raster-grid/continuous-grid-heatmap": { input in
            var b = Builder(input, .grid)
            struct Box { let row: Row; let x1, x2, y1, y2: Double }
            let boxes = try input.rows.map { row -> Box in
                let box = Box(row: row, x1: try row.number("x1"), x2: try row.number("x2"), y1: try row.number("y1"), y2: try row.number("y2"))
                guard box.x1 < box.x2 else { throw row.issue(.range, "x1 must be below x2", "x2") }
                guard box.y1 < box.y2 else { throw row.issue(.range, "y1 must be below y2", "y2") }
                return box
            }
            // Sweep in x; only boxes that are still open can overlap the next one.
            var open: [Box] = []
            for box in boxes.sorted(by: { $0.x1 < $1.x1 }) {
                open.removeAll { $0.x2 <= box.x1 }
                if let other = open.first(where: { $0.y1 < box.y2 && box.y1 < $0.y2 }) {
                    throw box.row.issue(.geometry, "the cell overlaps row \(other.row.index)")
                }
                open.append(box)
            }
            let scale = try b.scale(.sequential, try input.text("valueUnit"), try input.rows.map { try $0.number("value") }, legend: input.flag("showLegend"))
            let xs = boxes.flatMap { [$0.x1, $0.x2] }, ys = boxes.flatMap { [$0.y1, $0.y2] }
            let (x0, x1, y0, y1) = (xs.min() ?? 0, xs.max() ?? 1, ys.min() ?? 0, ys.max() ?? 1)
            let covered = boxes.reduce(0) { $0 + ($1.x2 - $1.x1) * ($1.y2 - $1.y1) }, whole = (x1 - x0) * (y1 - y0)
            if covered < whole * (1 - tolerance) { b.diagnose(.missing, "\(b.text(((1 - covered / whole) * 1000).rounded() / 10)) % of the grid has no cell and stays empty") }
            b.panel(x: exact(b, try input.text("xUnit"), x0, x1), y: exact(b, try input.text("yUnit"), y0, y1))
            b.add(.blocks(try boxes.map { Layer.Block(id: "row\($0.row.index)", x1: $0.x1, x2: $0.x2, y1: $0.y1, y2: $0.y2, paint: Paint(scale.role(try $0.row.number("value"))), outlined: false) }))
            for box in boxes { b.item(box.row, x: at((box.x1 + box.x2) / 2), y: at((box.y1 + box.y2) / 2)) }
            return b.done()
        },
        "indexed-grids/heatmap-records/ordinal-bubble-matrix": { input in
            try input.unique("row", "column")
            let rows = try input.names("row"), columns = try input.names("column"), limit = try input.points("maxRadius")
            let sizes = try input.rows.map { try $0.number("magnitude") }, largest = sizes.max() ?? 0
            var b = Builder(input, .grid)
            b.note("Area shows \(try input.text("unit")); the largest circle is \(b.text(largest))")
            b.panel(x: Axis("", .category(columns), grid: true), y: Axis("", .category(rows), grid: true))
            b.diagnose(.missing, try input.missingPairs(rows, "row", columns, "column").map { "\($0) · \($1)" }, "no value supplied, position left empty")
            b.diagnose(.invisible, zip(input.rows, sizes).filter { $1 == 0 }.map(\.0.identity), "zero has no circle")
            b.add(.points(try zip(input.rows, sizes).filter { $1 > 0 }.map {
                Layer.Point(id: "row\($0.index)", x: category(try $0.text("column")), y: category(try $0.text("row")), radius: symbolRadius($1, largest, limit), paint: Paint(.area))
            }))
            for row in input.rows { b.item(row, x: category(try row.text("column")), y: category(try row.text("row"))) }
            return b.done()
        },
        "fields/function-curve/sampled-function-curve": { input in
            try input.increasing(input.rows, "x")
            let data = try points(input.rows, "x", "value"), sampling = try input.text("sampling")
            // The one form that names a number is compared with the samples.
            if sampling.lowercased().hasPrefix("regular step ") {
                guard let step = Double(sampling.dropFirst("regular step ".count)), step > 0 else { throw input.declaration("sampling", "'\(sampling)' names no step") }
                if let after = Statements.unevenStep(data.map(\.x), step: step) {
                    throw input.declaration("sampling", "the step after \(input.format.exact(after)) is not \(input.format.exact(step))")
                }
            }
            var b = Builder(input, .series)
            b.note("Function: \(try input.text("functionIdentity")); sampling: \(try input.text("sampling"))")
            b.diagnose(.convention, "straight segments join the samples; behaviour between them is not known")
            b.panel(x: try b.values(try input.text("xUnit"), data.map(\.x)), y: try b.values(try input.text("valueUnit"), data.map(\.y)))
            b.add(.lines([Layer.Line(id: "function", points: data, paint: Paint(.area))]))
            if input.flag("showSampleSites") || data.count == 1 { b.add(.points(markers(data, id: "function", radius: 3))) }
            for (row, p) in zip(input.rows, data) { b.item(row, x: at(p.x), y: at(p.y)) }
            return b.done()
        },
    ]

    enum StackMode { case absolute, share, centered, wiggle }

    static func stackedArea(_ input: Input, _ mode: StackMode) throws -> ChartPlan {
        try input.unique("series", "x")
        let groups = try input.groups("series"), unit = try input.text("unit")
        let grid = try groups[0].rows.map { try $0.number("x") }
        for (_, rows) in groups {
            try input.increasing(rows, "x")
            guard try rows.map({ try $0.number("x") }) == grid else {
                throw rows[0].issue(.incomplete, "every series needs the same coordinates; a missing component is not zero", "x")
            }
        }
        try needsTwo(groups[0].rows, "a stacked area")
        var b = Builder(input, .series)
        let slots = b.series(groups.map(\.name), legend: input.flag("showLegend"), as: .fill)
        var bands = groups.map { _ in [Layer.Area.Sample]() }
        var anchors: [(row: Row, x: Double, y: Double, extra: String)] = []
        let bases = mode == .wiggle ? wiggle(try groups.map { try $0.rows.map { try $0.number("value") } }) : []
        for (i, x) in grid.enumerated() {
            let parts = try stack(input, groups.map { $0.rows[i] }, order: slots, by: "series", normalized: mode == .share)
            let total = parts.last?.end ?? 0, shift = mode == .centered ? -total / 2 : mode == .wiggle ? bases[i] : 0
            for part in parts {
                bands[part.index].append(.init(x: x, low: part.start + shift, high: part.end + shift))
                anchors.append((part.row, x, (part.start + part.end) / 2 + shift, mode == .share ? share(b, part) : "total \(b.text(total))"))
            }
        }
        let xAxis = b.values(input.title("xUnit"), grid[0], grid[grid.count - 1], grid: false)
        switch mode {
        case .absolute: b.panel(x: xAxis, y: try b.values(unit, bands.flatMap { $0.map(\.high) }, zero: true))
        case .share: b.panel(x: xAxis, y: percentAxis("share of \(unit)", grid: true, format: input.format))
        case .centered, .wiggle:
            var y = try b.values(unit, bands.flatMap { $0.flatMap { [$0.low, $0.high] } })
            y.hidden = true
            b.panel(x: xAxis, y: y)
        }
        for (i, group) in groups.enumerated() {
            b.add(.areas([Layer.Area(id: group.name, samples: bands[i], paint: Paint(.categorical(i), opacity: 0.85), key: Builder.key(i))]))
        }
        for a in anchors { b.item(a.row, x: at(a.x), y: at(a.y), extra: a.extra) }
        if mode == .absolute || mode == .share { b.add(zeroRule()) } else { b.note("Thickness shows \(unit); the vertical position has no meaning") }
        return b.done()
    }

    /// The lower edge of a stream whose layers change their slope as little as possible (Byron and Wattenberg, 2008).
    static func wiggle(_ layers: [[Double]]) -> [Double] {
        guard let count = layers.first?.count, count > 0 else { return [] }
        var out = [0.0]
        for j in 1..<max(count, 1) {
            var below = 0.0, moved = 0.0, total = 0.0
            for layer in layers {
                let step = layer[j] - layer[j - 1]
                moved += (below + step / 2) * layer[j]
                total += layer[j]
                below += step
            }
            out.append(out[j - 1] - (total > 0 ? moved / total : 0))
        }
        return out
    }

    static func addBand(_ b: inout Builder, _ rows: [Row], opacity: Double, low: String = "lower", high: String = "upper") throws {
        guard rows.count > 1 else { return }
        b.add(.areas([Layer.Area(id: "band", samples: try rows.map { .init(x: try $0.number("x"), low: try $0.number(low), high: try $0.number(high)) }, paint: Paint(.area, opacity: opacity))]))
    }

    static func centerWithBand(_ input: Input, center: String, note: String, opacity: Double, reference: Double? = nil, dashed: Bool = false) throws -> ChartPlan {
        try input.increasing(input.rows, "x")
        try input.bounds(input.rows, "lower", center, "upper")
        var b = Builder(input, .interval)
        b.note(note)
        let data = try points(input.rows, "x", center)
        let extremes = try input.rows.flatMap { [try $0.number("lower"), try $0.number("upper")] }
        b.panel(x: try b.values("", data.map(\.x), grid: false), y: try b.values(try input.text("unit"), extremes + [reference].compactMap(\.self)))
        try addBand(&b, input.rows, opacity: opacity)
        if input.rows.count == 1 {
            b.add(.rules([Layer.Rule(direction: .vertical, at: at(data[0].x), from: extremes[0], to: extremes[1], paint: Paint(.area))]))
        }
        if let reference { b.add(Self.reference(.horizontal, at: reference)) }
        b.add(.lines([Layer.Line(id: "center", points: data, paint: Paint(.area), stroke: dashed ? .dashed : .theme)]))
        b.add(.points(markers(data, id: "center")))
        for (row, p) in zip(input.rows, data) { b.item(row, x: at(p.x), y: at(p.y)) }
        return b.done()
    }

    struct Span { let from: CivilDate; let to: CivilDate; let start: Double; let end: Double }

    static func dates(_ input: Input, _ time: CivilTime) throws -> [Span] {
        try input.rows.map { row in
            guard let from = CivilDate(try row.text("start")), let to = CivilDate(try row.text("end")) else {
                throw row.issue(.schema, "expected an ISO 8601 date", "start")
            }
            guard from < to else { throw row.issue(.order, "end must be after start", "end") }
            return Span(from: from, to: to, start: try time.days(from), end: try time.days(to))
        }
    }

    /// The data range itself, with round ticks inside it.
    static func exact(_ b: Builder, _ title: String, _ low: Double, _ high: Double, grid: Bool = false) -> Axis {
        let nice = Ticks.nice(low, high, format: b.input.format, extend: false)
        return Axis(title, .number(lower: nice.lower, upper: nice.upper), ticks: nice.ticks, grid: grid)
    }
}
