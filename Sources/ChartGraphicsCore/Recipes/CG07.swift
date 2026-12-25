// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Distributions and uncertainty.
extension Planner {
    /// Five numbers with the observations outside the fences.
    struct Box { let name: String; let low, q1, median, q3, high: Double; let outliers: [Double] }

    /// Linear interpolation between order statistics (type 7).
    static func quantile(_ sorted: [Double], _ p: Double) -> Double {
        let h = Double(sorted.count - 1) * p, i = Int(h.rounded(.down))
        guard i + 1 < sorted.count else { return sorted[sorted.count - 1] }
        return sorted[i] + (h - Double(i)) * (sorted[i + 1] - sorted[i])
    }

    /// Whiskers end at the most extreme observations within 1.5 interquartile ranges.
    static func box(_ name: String, _ values: [Double]) -> Box {
        let s = values.sorted(), q1 = quantile(s, 0.25), q3 = quantile(s, 0.75), reach = 1.5 * (q3 - q1)
        let inside = s.filter { $0 >= q1 - reach && $0 <= q3 + reach }
        return Box(name: name, low: inside.first ?? q1, q1: q1, median: quantile(s, 0.5), q3: q3, high: inside.last ?? q3,
                   outliers: s.filter { $0 < q1 - reach || $0 > q3 + reach })
    }

    static func addBoxes(_ b: inout Builder, _ boxes: [Box]) {
        b.add(.rules(boxes.flatMap { box in
            [(box.low, box.q1), (box.q3, box.high)].filter { $0.0 != $0.1 }.map { Layer.Rule(direction: .vertical, at: category(box.name), from: $0.0, to: $0.1, paint: Paint(.label)) }
        }))
        b.add(.cells(boxes.flatMap { box in
            [("cap-low", box.low), ("cap-high", box.high)].map { Layer.Cell(id: "\($0):\(box.name)", x: category(box.name), y: at($1), width: .ratio(0.25), height: .points(1.5), paint: Paint(.label)) }
        }))
        b.add(.bars(boxes.filter { $0.q1 != $0.q3 }.map { Layer.Bar(id: "box:\($0.name)", category: $0.name, start: $0.q1, end: $0.q3, paint: Paint(.area), width: .ratio(0.5)) }, horizontal: false))
        b.add(.cells(boxes.map { Layer.Cell(id: "median:\($0.name)", x: category($0.name), y: at($0.median), width: .ratio(0.5), height: .points(2.5), paint: Paint($0.q1 == $0.q3 ? .label : .contrast(on: .area))) }))
        b.add(.points(boxes.flatMap { box in box.outliers.enumerated().map { Layer.Point(id: "outlier:\(box.name)#\($0)", x: category(box.name), y: at($1), radius: 3, symbol: .ring, paint: Paint(.area)) } }))
        for box in boxes {
            b.item(box.name, "low \(b.text(box.low)), q1 \(b.text(box.q1)), median \(b.text(box.median)), q3 \(b.text(box.q3)), high \(b.text(box.high))"
                   + (box.outliers.isEmpty ? "" : ", outliers \(box.outliers.map(b.text).joined(separator: " "))"), x: category(box.name), y: at(box.median))
        }
    }

    static let cg07: [String: Recipe] = [
        "sample-populations/box/grouped-sample-boxplot": { input in
            let order = try input.list("groupOrder")
            try input.covers(order, "groupOrder", field: "group")
            var b = Builder(input, .statistical)
            b.note("Quartiles: \(try input.text("quartileMethod")); whiskers: \(try input.text("whiskerPolicy"))")
            let groups = Dictionary(uniqueKeysWithValues: try input.groups("group").map { ($0.name, $0.rows) })
            let boxes = try order.map { name -> Box in
                let rows = groups[name] ?? []
                guard rows.count >= 5 else { throw rows[0].issue(.incomplete, "'\(name)' has \(rows.count) observations; at least five are required", "group") }
                return box(name, try rows.map { try $0.number("value") })
            }
            b.panel(x: b.categories("", order), y: try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }, grid: input.flag("grid")))
            addBoxes(&b, boxes)
            return b.done()
        },
        "sample-populations/box/prepared-boxplot": { input in
            try input.unique("group")
            try input.bounds(input.rows, "low", "q1", "median", "q3", "high")
            var b = Builder(input, .statistical)
            b.note("Prepared summaries; whiskers: \(try input.text("whiskers"))")
            b.panel(x: b.categories("", try input.names("group")), y: try b.values(try input.text("unit"), try input.rows.flatMap { [try $0.number("low"), try $0.number("high")] }))
            addBoxes(&b, try input.rows.map {
                Box(name: try $0.text("group"), low: try $0.number("low"), q1: try $0.number("q1"), median: try $0.number("median"), q3: try $0.number("q3"), high: try $0.number("high"), outliers: [])
            })
            return b.done()
        },
        "sample-populations/density/ridgeline-density": { input in
            try input.unique("group", "x")
            let groups = try input.groups("group"), overlap = try input.setting("curveOverlap")
            guard overlap <= 2 else { throw ChartIssue(.range, "an overlap above 2 hides whole curves", path: "/parameters/curveOverlap") }
            let support = try groups[0].rows.map { try $0.number("x") }
            let largest = try input.rows.map { try $0.number("density") }.max() ?? 0
            var b = Builder(input, .statistical)
            b.note("Estimator: \(try input.text("estimator")); one common height scale, largest density \(b.text(largest)) \(try input.text("densityUnit"))")
            if overlap > 0 { b.diagnose(.convention, "curves may cover up to \(b.text(overlap)) lanes above their own") }
            let height = largest > 0 ? 0.85 * (1 + overlap) / largest : 0
            var y = b.lanes("", groups.map(\.name), pad: 0.1)
            y.scale = .number(lower: 0.0 - Double(groups.count - 1) - 0.05, upper: max(1, 0.85 * (1 + overlap) + 0.05))
            b.panel(x: exact(b, try input.text("xUnit"), support.min() ?? 0, support.max() ?? 1), y: y)
            for (lane, group) in groups.enumerated() {
                try input.increasing(group.rows, "x")
                try needsTwo(group.rows, "a density curve")
                guard try group.rows.map({ try $0.number("x") }) == support else { throw group.rows[0].issue(.incomplete, "every density curve needs the same support", "x") }
                let base = 0.0 - Double(lane), data = try points(group.rows, "x", "density").map { PlanPoint($0.x, base + $0.y * height) }
                b.add(.areas([Layer.Area(id: group.name, samples: data.map { .init(x: $0.x, low: base, high: $0.y) }, paint: Paint(.area, opacity: overlap > 0 ? 0.6 : 0.35))]))
                b.add(.lines([Layer.Line(id: group.name, points: data, paint: Paint(.area))]))
                for (row, p) in zip(group.rows, data) { b.item(row, x: at(p.x), y: at(p.y)) }
            }
            return b.done()
        },
        "sample-populations/dot/grouped-strip-with-summary": { input in
            try input.unique("group", "sample")
            let summary = try input.text("summary")
            guard ["median", "mean"].contains(summary) else { throw ChartIssue(.unsupported, "summary '\(summary)' is not supported; use median or mean", path: "/context/summary") }
            let groups = try input.groups("group")
            var b = Builder(input, .statistical)
            b.panel(x: b.categories("", groups.map(\.name)), y: try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }))
            b.legend = [LegendEntry(label: "Observation", paint: Paint(.area), swatch: .symbol(.circle)), LegendEntry(label: summary.capitalized, paint: Paint(.label), swatch: .line(Stroke(width: 2.5)))]
            for (name, rows) in groups {
                let values = try rows.map { try $0.number("value") }
                let center = summary == "median" ? quantile(values.sorted(), 0.5) : try input.finite(values.reduce(0, +), "the sum") / Double(values.count)
                if input.flag("showRange") { b.add(.rules([Layer.Rule(direction: .vertical, at: category(name), from: values.min(), to: values.max(), paint: Paint(.muted))])) }
                b.add(.points(try rows.map { Layer.Point(id: "row\($0.index)", x: category(name), y: at(try $0.number("value")), radius: 3, paint: Paint(.area, opacity: 0.75)) }))
                b.add(.cells([Layer.Cell(id: "summary:\(name)", x: category(name), y: at(center), width: .ratio(0.5), height: .points(2.5), paint: Paint(.label))]))
                coincident(&b, values.map { PlanPoint(0, $0) }, in: name)
                for row in rows { b.item(row, x: category(name), y: at(try row.number("value"))) }
                b.item("\(name), \(summary)", "\(b.text(center)) of \(rows.count) observations", x: category(name), y: at(center))
            }
            return b.done()
        },
        "sample-populations/estimate-interval/forest-effect-interval": { input in try groupIntervals(input) },
        "sample-populations/estimate-interval/mean-error-band": { input in
            return try centerWithBand(input, center: "estimate", note: try level(input) + referenceNote(input), opacity: 0.3, reference: input.context["reference"]?.numberValue)
        },
        "sample-populations/histogram/barcode-distribution": { input in
            let groups = try input.groups("group"), opacity = try input.setting("tickOpacity")
            var b = Builder(input, .statistical)
            b.note("Each tick is one observation; its height has no meaning")
            b.panel(x: try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }, grid: false), y: b.lanes("", groups.map(\.name)))
            for (lane, group) in groups.enumerated() {
                let y = 0.0 - Double(lane)
                b.add(.rules(try group.rows.map { Layer.Rule(direction: .vertical, at: at(try $0.number("value")), from: y - 0.38, to: y + 0.38, paint: Paint(.area, opacity: opacity)) }))
                coincident(&b, try group.rows.map { PlanPoint(try $0.number("value"), y) }, in: group.name)
                for row in group.rows { b.item(row, x: at(try row.number("value")), y: at(y)) }
            }
            return b.done()
        },
        "sample-populations/histogram/empirical-cdf": { input in
            let groups = try input.groups("group")
            var b = Builder(input, .statistical)
            b.note("Weights: \(try input.text("weightPolicy")); each group is normalized separately")
            let slots = b.series(groups.map(\.name), as: .line)
            b.panel(x: try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }, grid: false),
                    y: Axis("fraction at or below", .number(lower: 0, upper: 1), ticks: [0, 0.25, 0.5, 0.75, 1].map { Tick($0, b.text($0)) }, grid: true))
            for (name, rows) in groups {
                let sorted = try rows.map { try $0.number("value") }.sorted(), slot = slots[name] ?? 0
                var jumps: [PlanPoint] = []
                for (i, v) in sorted.enumerated() {
                    let p = PlanPoint(v, Double(i + 1) / Double(sorted.count))
                    if jumps.last?.x == v { jumps[jumps.count - 1] = p } else { jumps.append(p) }
                }
                b.add(.lines([Layer.Line(id: name, points: [PlanPoint(sorted[0], 0)] + steps(jumps), paint: Paint(.categorical(slot)), stroke: .categorical(slot))]))
                b.add(.points(markers(jumps, id: name, symbol: .categorical(slot), role: .categorical(slot))))
                for p in jumps {
                    let ties = sorted.filter { $0 == p.x }.count
                    b.item("\(name), \(b.text(p.x))", "fraction \(b.text(p.y))" + (ties > 1 ? ", \(ties) equal observations" : ""), x: at(p.x), y: at(p.y))
                }
            }
            return b.done()
        },
        "sample-populations/histogram/overlapping-frequency-histogram": { input in
            let groups = try input.groups("group")
            let totals = try groups.map { try $0.rows.reduce(0) { $0 + (try $1.number("count")) } }
            return try layeredHistogram(input, "count", "count") { b in
                if Set(totals).count > 1 {
                    b.diagnose(.comparability, "group totals differ (\(zip(groups, totals).map { "\($0.name) \(b.text($1))" }.joined(separator: ", "))); compare counts with care")
                }
            }
        },
        "sample-populations/histogram/relative-frequency-histogram": { input in
            for (name, rows) in try input.groups("group") {
                let sum = try rows.reduce(0) { $0 + (try $1.number("fraction")) }
                guard near(sum, 1) else { throw rows[0].issue(.sum, "the fractions of '\(name)' sum to \(input.format.string(sum)), not 1", "fraction") }
            }
            return try layeredHistogram(input, "fraction", "fraction of group") { _ in }
        },
        "sample-populations/histogram/repeated-histograms": { input in
            let groups = try input.groups("group"), edges = try commonBins(input, groups)
            for row in input.rows where try row.integer("count") < 0 { throw row.issue(.range, "counts are never negative", "count") }
            let closure = try input.text("closure")
            guard ["left", "right"].contains(closure) else { throw input.declaration("closure", "closure is left or right") }
            var b = Builder(input, .facets)
            b.note("Bins closed on the \(closure)")
            b.panelColumns = columns(groups.count)
            let y = try b.values("count", try input.rows.map { try $0.number("count") }, zero: true)
            for (name, rows) in groups {
                b.panel(name, x: histogramAxis(b, "", edges), y: y)
                b.add(.blocks(try zip(rows, edges).map { block("row\($0.index)", $1, 0, try $0.number("count"), Paint(.area)) }))
                b.add(zeroRule())
                for (row, bin) in zip(rows, edges) { b.item(row, x: at((bin.0 + bin.1) / 2), y: at(try row.number("count"))) }
            }
            return b.done()
        },
        "sample-populations/histogram/sample-frequency-histogram": { input in
            let limits = (input.parameters["thresholds"]?.arrayValue ?? []).compactMap(\.numberValue)
            func fail(_ message: String) -> ChartIssue { ChartIssue(.order, message, path: "/parameters/thresholds") }
            let edges = Array(zip(limits, limits.dropFirst()))
            guard edges.allSatisfy({ $0.0 < $0.1 }) else { throw fail("thresholds must increase strictly") }
            guard edges.allSatisfy({ near($0.1 - $0.0, edges[0].1 - edges[0].0, scale: $0.1) }) else { throw fail("thresholds must be equally spaced") }
            var counts = edges.map { _ in 0 }
            for row in input.rows {
                let v = try row.number("value")
                guard v >= limits[0], v <= limits[limits.count - 1] else { throw row.issue(.range, "the observation lies outside the thresholds", "value") }
                // Left-closed; the last bin also contains its upper edge.
                counts[min(counts.count - 1, (limits.firstIndex { $0 > v } ?? limits.count) - 1)] += 1
            }
            var b = Builder(input, .statistical)
            b.note("Counted from \(input.rows.count) observations; bins: \(try input.text("binClosure"))")
            b.panel(x: histogramAxis(b, try input.text("unit"), edges), y: try b.values("count", counts.map(Double.init), zero: true, grid: input.flag("grid")))
            b.add(.blocks(zip(edges, counts).enumerated().map { block("bin\($0)", $1.0, 0, Double($1.1), Paint(.area)) }))
            b.add(zeroRule())
            for (bin, count) in zip(edges, counts) { b.item("\(b.text(bin.0)) to \(b.text(bin.1))", "count \(count)", x: at((bin.0 + bin.1) / 2), y: at(Double(count))) }
            return b.done()
        },
        "sample-populations/histogram/stacked-frequency-histogram": { input in
            let groups = try input.groups("component"), edges = try commonBins(input, groups)
            var b = Builder(input, .statistical)
            let slots = b.series(groups.map(\.name), as: .fill)
            let parts = try edges.indices.map { i in try stack(input, groups.map { $0.rows[i] }, order: slots, by: "component", value: "count") }
            b.panel(x: histogramAxis(b, try input.text("unit"), edges), y: try b.values("count", parts.map { $0.last?.end ?? 0 }, zero: true))
            for (bin, parts) in zip(edges, parts) {
                b.add(.blocks(parts.filter { $0.end > $0.start }.map { block("row\($0.row.index)", bin, $0.start, $0.end, Paint(.categorical($0.index)), key: Builder.key($0.index)) }))
                for part in parts { b.item(part.row, x: at((bin.0 + bin.1) / 2), y: at(part.end), extra: "bin total \(b.text(parts.last?.end ?? 0))") }
            }
            if input.flag("showZeroRule") { b.add(zeroRule()) }
            return b.done()
        },
        "sample-populations/histogram/variable-width-density-histogram": { input in
            let edges = try bins(input.rows, "lo", "hi", equalWidth: false, contiguous: false)
            guard edges.count == input.rows.count else { throw input.rows[0].issue(.duplicate, "a bin occurs twice", "lo") }
            let masses = try input.rows.map { try $0.number("mass") }, sum = masses.reduce(0, +)
            guard near(sum, 1) else { throw ChartIssue(.sum, "the masses sum to \(input.format.string(sum)), not 1", path: "/data") }
            let heights = try zip(edges, masses).map { try input.finite($1 / ($0.1 - $0.0), "the density") }
            var b = Builder(input, .statistical)
            let unit = try input.text("unit")
            b.note("Area shows probability mass; height is mass divided by bin width")
            if zip(edges, edges.dropFirst()).contains(where: { !near($0.1, $1.0, scale: $0.1) }) { b.diagnose(.missing, "the bins leave a gap") }
            b.panel(x: histogramAxis(b, unit, edges), y: try b.values("mass per \(unit)", heights, zero: true))
            b.add(.blocks(zip(input.rows, zip(edges, heights)).map { block("row\($0.index)", $1.0, 0, $1.1, Paint(.area)) }))
            if input.flag("showZeroRule") { b.add(zeroRule()) }
            for (row, (bin, height)) in zip(input.rows, zip(edges, heights)) { b.item(row, x: at((bin.0 + bin.1) / 2), y: at(height), extra: "density \(b.text(height))") }
            return b.done()
        },
        "sample-populations/quantile/quantile-quantile": { input in
            try input.increasing(input.rows, "probability")
            for (a, c) in zip(input.rows, input.rows.dropFirst()) {
                for field in ["x", "y"] where try c.number(field) < a.number(field) { throw c.issue(.order, "quantiles never decrease with the probability", field) }
            }
            let data = try points(input.rows, "x", "y"), unit = try input.text("unit")
            var b = Builder(input, .statistical)
            let axis = try b.values(unit, data.flatMap { [$0.x, $0.y] })
            guard case .number(let low, let high) = axis.scale else { throw ChartIssue(.unsupported, "expected a numeric axis") }
            var x = axis, y = axis
            (x.title, y.title) = ("quantiles of x, \(unit)", "quantiles of y, \(unit)")
            b.panel(x: x, y: y, equalUnits: true)
            if input.flag("equalityReference") {
                b.add(.lines([Layer.Line(id: "equality", points: [PlanPoint(low, low), PlanPoint(high, high)], paint: Paint(.label), stroke: .dashed)]))
                b.legend.append(LegendEntry(label: "Equal quantiles", paint: Paint(.label), swatch: .line(.dashed)))
            }
            b.add(.points(markers(data, id: "quantile", radius: 3.5)))
            for (row, p) in zip(input.rows, data) { b.item(row, x: at(p.x), y: at(p.y)) }
            return b.done()
        },
        "sample-populations/hexbin/rectangular-binned-bubble": { input in
            try input.unique("x", "y")
            let widths = [try input.declaredNumber("binWidthX"), try input.declaredNumber("binWidthY")]
            for (field, width) in zip(["x", "y"], widths) {
                guard width > 0 else { throw input.declaration("binWidth\(field.uppercased())", "a bin width is positive") }
                let origin = try input.rows.map { try $0.number(field) }.min() ?? 0
                for row in input.rows {
                    let step = (try row.number(field) - origin) / width
                    guard near(step, step.rounded(), scale: step) else { throw row.issue(.geometry, "the bin centre is off the declared grid", field) }
                }
            }
            let sizes = try input.rows.map { try $0.number("count") }, largest = sizes.max() ?? 0
            let data = try points(input.rows, "x", "y")
            var b = Builder(input, .statistical)
            b.note("Area shows \(try input.text(input.isCurrent ? "countUnit" : "weightUnit")); the largest circle is \(b.text(largest))")
            b.note("Bins of \(b.text(widths[0])) by \(b.text(widths[1]))")
            func axis(_ title: String, _ values: [Double], _ width: Double) -> Axis {
                exact(b, title, (values.min() ?? 0) - width / 2, (values.max() ?? 0) + width / 2, grid: true)
            }
            b.panel(x: axis(try input.text("xUnit"), data.map(\.x), widths[0]), y: axis(try input.text("yUnit"), data.map(\.y), widths[1]))
            b.diagnose(.invisible, zip(input.rows, sizes).filter { $1 == 0 }.map(\.0.identity), "an empty bin has no circle")
            b.add(.points(zip(data, sizes).enumerated().filter { $1.1 > 0 }.map {
                Layer.Point(id: "row\($0)", x: at($1.0.x), y: at($1.0.y), radius: symbolRadius($1.1, largest, 13.5), paint: Paint(.area))
            }))
            for (row, p) in zip(input.rows, data) { b.item(row, x: at(p.x), y: at(p.y)) }
            return b.done()
        },
    ]

    static func layeredHistogram(_ input: Input, _ field: String, _ title: String, check: (inout Builder) -> Void) throws -> ChartPlan {
        let groups = try input.groups("group"), edges = try commonBins(input, groups), opacity = try input.setting("opacity")
        let lines = input.choice("mark") == "lines"
        var b = Builder(input, .statistical)
        let slots = lines ? b.series(groups.map(\.name), as: .line) : b.series(groups.map(\.name), as: .fill, opacity: opacity)
        b.note(lines ? "Each line joins the middles of the bins" : "The bars overlap; they do not add up")
        check(&b)
        b.panel(x: histogramAxis(b, try input.text("unit"), edges), y: try b.values(title, try input.rows.map { try $0.number(field) }, zero: true))
        for (name, rows) in groups {
            let slot = slots[name] ?? 0
            if lines {
                addSeries(&b, name, try zip(rows, edges).map { PlanPoint(($1.0 + $1.1) / 2, try $0.number(field)) }, slot: slot)
                for (row, bin) in zip(rows, edges) { b.item(row, x: at((bin.0 + bin.1) / 2), y: at(try row.number(field))) }
                continue
            }
            b.add(.blocks(try zip(rows, edges).map { block("row\($0.index)", $1, 0, try $0.number(field), Paint(.categorical(slot), opacity: opacity), key: Builder.key(slot)) }))
            // Outlines keep hidden steps readable.
            let top = try zip(rows, edges).flatMap { [PlanPoint($1.0, try $0.number(field)), PlanPoint($1.1, try $0.number(field))] }
            b.add(.lines([Layer.Line(id: "outline:\(name)", points: top, paint: Paint(.categorical(slot)), stroke: .categorical(slot))]))
            for (row, bin) in zip(rows, edges) { b.item(row, x: at((bin.0 + bin.1) / 2), y: at(try row.number(field))) }
        }
        b.add(zeroRule())
        return b.done()
    }
}
