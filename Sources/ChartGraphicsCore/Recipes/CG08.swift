// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Indexed and temporal series: areas, gaps and ranks; finance and differences; timelines and events.
extension Planner {
    static let cg08: [String: Recipe] = cg08Areas.merging(cg08Finance) { a, _ in a }.merging(cg08Time) { a, _ in a }

    static let cg08Areas: [String: Recipe] = [
        "indexed-series/area/streamgraph": { input in try stackedArea(input, input.choice("baseline") == "wiggle" ? .wiggle : .centered) },
        "indexed-series/area/faceted-area-series": { input in try facetedSeries(input, filled: true) },
        "indexed-series/line/faceted-series": { input in try facetedSeries(input, filled: false) },
        "indexed-series/area/rank-ribbon": { input in
            try input.unique("series", "x")
            try input.bounds(input.rows, "lower", "upper")
            let groups = try input.groups("series"), opacity = try input.setting("opacity")
            var b = Builder(input, .series)
            let slots = b.series(groups.map(\.name), as: .fill, opacity: opacity)
            b.panel(x: try b.values(input.title("xUnit"), try input.rows.map { try $0.number("x") }, grid: false),
                    y: try b.values(try input.text("unit"), try input.rows.flatMap { [try $0.number("lower"), try $0.number("upper")] }))
            for (name, rows) in groups {
                try input.increasing(rows, "x")
                try needsTwo(rows, "a ribbon")
                b.add(.areas([Layer.Area(id: name, samples: try rows.map { .init(x: try $0.number("x"), low: try $0.number("lower"), high: try $0.number("upper")) },
                                         paint: Paint(.categorical(slots[name] ?? 0), opacity: opacity), key: Builder.key(slots[name] ?? 0))]))
                for row in rows { b.item(row, x: at(try row.number("x")), y: at((try row.number("lower") + row.number("upper")) / 2)) }
            }
            b.diagnose(.convention, "where ribbons cross, the later series lies on top")
            return b.done()
        },
        "indexed-series/connected-scatter/connected-scatter": { input in
            try input.unique("order")
            let rows = try input.rows.sorted { try $0.number("order") < $1.number("order") }
            let data = try points(rows, "x", "y")
            var b = Builder(input, .series)
            b.note("Path order: \(try input.text("orderMeaning"))")
            b.panel(x: Builder.roomy(try b.values(try input.text("xUnit"), data.map(\.x)), below: 0.03, above: 0.03),
                    y: Builder.roomy(try b.values(try input.text("yUnit"), data.map(\.y)), below: 0.06, above: 0.06))
            coincident(&b, data)
            b.add(.shapes([Layer.Shape(id: "path", steps: Geometry.polyline(data), line: Paint(.area))]))
            if input.flag("showMarkers") || data.count == 1 {
                // Overlay shapes lie above marks, so the arrows show the direction and the points stay visible.
                b.add(.points(markers(data, id: "state", radius: 3.5)))
            }
            b.add(.arrows(zip(data, data.dropFirst()).enumerated().filter { $1.0 != $1.1 }.map {
                Layer.Arrow(id: "step\($0)", fromX: at($1.0.x), fromY: at($1.0.y), toX: at($1.1.x), toY: at($1.1.y), paint: Paint(.area), head: 6, trim: 5)
            }))
            // The first and the last number stand on the side that the path does not use.
            let n = data.count - 1, left = n > 0 && data[1].x >= data[0].x, right = n > 0 && data[n].x >= data[n - 1].x
            b.add(.labels(try (n > 0 ? [(0, left), (n, !right)] : [(0, false)]).map { i, leading in
                Layer.Label(text: b.text(try rows[i].number("order")), x: at(data[i].x), y: at(data[i].y), role: .nodeLabel, anchor: leading ? .leading : .trailing, distance: 7)
            }))
            for (row, p) in zip(rows, data) { b.item(row, x: at(p.x), y: at(p.y)) }
            return b.done()
        },
        "indexed-series/line/cumulative-sum-line": { input in
            try input.increasing(input.rows, "step")
            for (a, c) in zip(input.rows, input.rows.dropFirst()) where try c.integer("step") != a.integer("step") + 1 {
                throw c.issue(.incomplete, "step \(try a.integer("step") + 1) is missing; an increment cannot be skipped", "step")
            }
            let initial = try input.declaredNumber("initialTotal")
            var total = initial
            let data = try input.rows.map { row -> PlanPoint in
                total = try input.finite(total + (try row.number("delta")), "the running total")
                return PlanPoint(try row.number("step"), total)
            }
            var b = Builder(input, .series)
            b.note("Running total from \(b.text(initial))")
            b.panel(x: try b.values("step", data.map(\.x), grid: false), y: try b.values(try input.text("unit"), data.map(\.y) + [initial]))
            b.add(reference(.horizontal, at: initial))
            b.add(.lines([Layer.Line(id: "total", points: data, paint: Paint(.area))]))
            if input.flag("showMarkers") || data.count == 1 { b.add(.points(markers(data, id: "total", radius: 3))) }
            for (row, p) in zip(input.rows, data) { b.item(row, x: at(p.x), y: at(p.y), extra: "total \(b.text(p.y))") }
            return b.done()
        },
        "indexed-series/line/seasonal-cycle-plot": { input in
            try input.unique("season", "period")
            let seasons = try input.declaredList("seasonOrder")
            try input.covers(seasons, "seasonOrder", field: "season")
            let periods = Array(Set(try input.rows.map { try $0.number("period") })).sorted()
            let first = periods[0], span = max(1, periods[periods.count - 1] - first)
            var b = Builder(input, .series)
            b.note("Within each of the \(try input.text("cycle")), the \(try input.text("period")) runs from \(b.text(first)) to \(b.text(periods[periods.count - 1]))")
            b.panel(x: b.lanes("", seasons, vertical: false, pad: 0.5), y: try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }))
            for (lane, season) in seasons.enumerated() {
                let rows = try input.rows.filter { try $0.text("season") == season }.sorted { try $0.number("period") < $1.number("period") }
                let data = try rows.map { PlanPoint(Double(lane) - 0.36 + (periods.count == 1 ? 0.36 : 0.72 * (try $0.number("period") - first) / span), try $0.number("value")) }
                let present = Set(try rows.map { try $0.number("period") })
                b.diagnose(.missing, periods.filter { !present.contains($0) }.map { "\(season) \(b.text($0))" }, "no observation, the line is interrupted")
                // A line only joins neighbouring periods.
                var run: [PlanPoint] = []
                var runs: [[PlanPoint]] = []
                for period in periods {
                    if let i = try rows.firstIndex(where: { try $0.number("period") == period }) { run.append(data[i]) } else if !run.isEmpty { runs.append(run); run = [] }
                }
                if !run.isEmpty { runs.append(run) }
                b.add(.lines(runs.filter { $0.count > 1 }.enumerated().map { Layer.Line(id: "\(season)#\($0)", points: $1, paint: Paint(.area)) }))
                b.add(.points(markers(data, id: season)))
                if lane > 0 { b.add(.rules([Layer.Rule(direction: .vertical, at: at(Double(lane) - 0.5), paint: Paint(.stroke), stroke: .hairline)])) }
                for (row, p) in zip(rows, data) { b.item(row, x: at(p.x), y: at(p.y)) }
            }
            return b.done()
        },
        "indexed-series/model-diagnostic/roc-curve": { input in
            try input.unique("order")
            let rows = try input.rows.sorted { try $0.number("order") < $1.number("order") }
            for (a, c) in zip(rows, rows.dropFirst()) {
                for field in ["fpr", "tpr"] where try c.number(field) < a.number(field) { throw c.issue(.order, "\(field) never decreases along the thresholds", field) }
            }
            let data = try points(rows, "fpr", "tpr")
            var b = Builder(input, .statistical)
            b.note("Population: \(try input.text("population")); positive label: \(try input.text("positiveLabel")); thresholds \(try input.text("thresholdOrder"))")
            if data.first != PlanPoint(0, 0) || data.last != PlanPoint(1, 1) { b.diagnose(.missing, "the curve does not reach both end points (0, 0) and (1, 1)") }
            let ticks = [0, 0.25, 0.5, 0.75, 1].map { Tick($0, b.text($0)) }
            b.panel(x: Axis("false-positive rate", .number(lower: 0, upper: 1), ticks: ticks, grid: true), y: Axis("true-positive rate", .number(lower: 0, upper: 1), ticks: ticks, grid: true), equalUnits: true)
            b.add(.lines([Layer.Line(id: "chance", points: [PlanPoint(0, 0), PlanPoint(1, 1)], paint: Paint(.label), stroke: .dashed)]))
            b.add(.shapes([Layer.Shape(id: "roc", steps: Geometry.polyline(data), line: Paint(.area))]))
            b.add(.points(markers(data, id: "roc", radius: 3)))
            b.legend = [LegendEntry(label: "Classifier", paint: Paint(.area), swatch: .line(.theme)), LegendEntry(label: "Chance", paint: Paint(.label), swatch: .line(.dashed))]
            for (row, p) in zip(rows, data) { b.item(row, x: at(p.x), y: at(p.y)) }
            return b.done()
        },
        "indexed-series/rank-change/rank-bump-series": { input in
            try input.unique("entity", "stage")
            let policy = try input.text("rankPolicy")
            guard try input.text("stageOrder").lowercased() == "ascending" else { throw ChartIssue(.unsupported, "stages are drawn in ascending order only", path: "/context/stageOrder") }
            if policy.lowercased().contains("unique") { try input.unique("stage", "rank") }
            let entities = try input.names("entity")
            let stages = Array(Set(try input.rows.map { try $0.integer("stage") })).sorted()
            let last = try input.rows.map { try $0.integer("rank") }.max() ?? 1
            var b = Builder(input, .series)
            b.note("Ranks: \(policy); the distance between ranks is not a difference in magnitude")
            let slots = b.series(entities, legend: false, as: .line)
            // The names stand to the right of the last stage, and long ones need more room there.
            let longest = Double(entities.map(\.count).max() ?? 0), room = Double(stages[stages.count - 1] - stages[0]) * min(0.35, longest * 0.016)
            b.panel(x: Axis("stage", .number(lower: Double(stages[0]) - 0.3, upper: Double(stages[stages.count - 1]) + max(0.3, room)), ticks: Ticks.integers(stages[0], stages[stages.count - 1], format: input.format)),
                    y: Axis("rank", .number(lower: -Double(last) - 0.4, upper: -0.6), ticks: Ticks.integers(1, last, format: input.format).map { Tick(-$0.value, $0.label) }, grid: true))
            for (name, rows) in try input.groups("entity") {
                let slot = slots[name] ?? 0
                let sorted = try rows.sorted { try $0.number("stage") < $1.number("stage") }
                var run: [PlanPoint] = []
                func flush() { if run.count > 1 { b.add(.lines([Layer.Line(id: "\(name)#\(b.panels[0].layers.count)", points: run, paint: Paint(.categorical(slot)), stroke: .categorical(slot))])) }; run = [] }
                for stage in stages {
                    if let row = try sorted.first(where: { try $0.integer("stage") == stage }) { run.append(PlanPoint(Double(stage), -(try row.number("rank")))) } else {
                        flush()
                        b.diagnose(.missing, "\(name) has no rank at stage \(stage)")
                    }
                }
                flush()
                let data = try sorted.map { PlanPoint(try $0.number("stage"), -(try $0.number("rank"))) }
                if input.flag("showMarkers") || data.count == 1 { b.add(.points(markers(data, id: name, radius: 4, symbol: .categorical(slot), role: .categorical(slot)))) }
                if let end = data.last { b.add(.labels([Layer.Label(text: name, x: at(end.x), y: at(end.y), role: .legendLabel, anchor: .trailing, distance: 7)])) }
                for (row, p) in zip(sorted, data) { b.item(row, x: at(p.x), y: at(p.y)) }
            }
            return b.done()
        },
        "indexed-series/rank-change/slope-comparison": { input in
            try input.unique("entity", "stage")
            let stages = try input.declaredList("stageOrder")
            guard stages.count == 2 else { throw input.declaration("stageOrder", "exactly two stages are compared, found \(stages.count)") }
            try input.covers(stages, "stageOrder", field: "stage")
            try input.complete(try input.names("entity"), "entity", stages, "stage")
            var b = Builder(input, .series)
            b.panel(x: Axis("", .number(lower: -0.35, upper: 1.35), ticks: [Tick(0, stages[0]), Tick(1, stages[1])]), y: Builder.roomy(try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }), below: 0.06, above: 0.06))
            var ends: [Layer.Label] = []
            for (name, rows) in try input.groups("entity") {
                let sorted = try rows.sorted { a, _ in try a.text("stage") == stages[0] }
                let data = [PlanPoint(0, try sorted[0].number("value")), PlanPoint(1, try sorted[1].number("value"))]
                b.add(.lines([Layer.Line(id: name, points: data, paint: Paint(.area))]))
                if input.flag("showMarkers") { b.add(.points(markers(data, id: name, radius: 3.5))) }
                ends.append(Layer.Label(text: name, x: at(0), y: at(data[0].y), role: .legendLabel, anchor: .leading, distance: 7))
                ends.append(Layer.Label(text: name, x: at(1), y: at(data[1].y), role: .legendLabel, anchor: .trailing, distance: 7))
                let change = data[1].y - data[0].y
                for (row, p) in zip(sorted, data) { b.item(row, x: at(p.x), y: at(p.y), extra: "change \(input.format.signed(change))") }
            }
            b.add(.labels(ends))
            let values = try input.rows.map { PlanPoint(try $0.text("stage") == stages[0] ? 0 : 1, try $0.number("value")) }
            coincident(&b, values)
            return b.done()
        },
        "indexed-series/rank-frames/ranked-bar-sequence": { input in
            try input.unique("frame", "id")
            let frames = Array(Set(try input.rows.map { try $0.integer("frame") })).sorted(), names = try input.names("id")
            for frame in frames {
                let present = Set(try input.rows.filter { try $0.integer("frame") == frame }.map { try $0.text("id") })
                if let gap = names.first(where: { !present.contains($0) }) { throw ChartIssue(.incomplete, "'\(gap)' has no value in frame \(frame)", path: "/data", identity: gap) }
            }
            let frame = Int(try input.setting("frame"))
            guard frames.contains(frame) else { throw ChartIssue(.reference, "frame \(frame) is not in the data", path: "/parameters/frame") }
            guard try input.text("tiePolicy") == "identity ascending" else { throw ChartIssue(.unsupported, "ties are broken by 'identity ascending' only", path: "/context/tiePolicy") }
            let rows = try input.rows.filter { try $0.integer("frame") == frame }.map { (row: $0, name: try $0.text("id"), value: try $0.number("value")) }
                .sorted { $0.value != $1.value ? $0.value > $1.value : $0.name.unicodeScalars.lexicographicallyPrecedes($1.name.unicodeScalars) }
            var b = Builder(input, .categorical)
            b.note("Frame \(frame) of \(frames.map(String.init).joined(separator: ", ")); \(try input.text("frameSemantics")); one scale for all frames")
            b.subject = "Frame \(frame)"
            b.panel(x: try b.values(try input.text("unit"), try input.rows.map { try $0.number("value") }, zero: true), y: b.categories("", rows.map(\.name)))
            b.add(.bars(rows.map { Layer.Bar(id: "row\($0.row.index)", category: $0.name, start: 0, end: $0.value, paint: Paint(.area)) }, horizontal: true))
            b.add(zeroRule(.vertical))
            for (i, entry) in rows.enumerated() { b.item(entry.name, "rank \(i + 1), value \(b.text(entry.value))", x: at(entry.value), y: category(entry.name)) }
            return b.done()
        },
        "indexed-series/signal-ridge/ordered-signal-ridgeline": { input in
            try input.unique("profile", "position")
            let spacing = try input.setting("laneSpacing")
            guard spacing > 0 else { throw ChartIssue(.range, "lanes need a positive spacing", path: "/parameters/laneSpacing") }
            let groups = try input.groups("profile").map { (name: $0.name, lane: try $0.rows[0].integer("lane"), rows: $0.rows) }.sorted { $0.lane < $1.lane }
            for (i, group) in groups.enumerated() {
                if let odd = try group.rows.first(where: { try $0.integer("lane") != group.lane }) { throw odd.issue(.reference, "profile '\(group.name)' uses two lanes", "lane") }
                guard group.lane == i else { throw group.rows[0].issue(.order, "lanes must run from 0 without gaps or repeats", "lane") }
            }
            let support = try groups[0].rows.map { try $0.number("position") }
            var b = Builder(input, .series)
            b.note("Every lane is offset by \(b.text(spacing)) \(try input.text("amplitudeUnit")); one amplitude scale; \(try input.text("offsetPolicy"))")
            let highest = try input.rows.map { try $0.number("amplitude") + spacing * $0.number("lane") }.max() ?? 1
            let lowest = try input.rows.map { try $0.number("amplitude") + spacing * $0.number("lane") }.min() ?? 0
            let room = max(highest - min(0, lowest), spacing) * 0.04
            b.panel(x: exact(b, try input.text("positionUnit"), support.min() ?? 0, support.max() ?? 1),
                    y: Axis("", .number(lower: min(0, lowest) - room, upper: highest + room), ticks: groups.map { Tick(Double($0.lane) * spacing, $0.name) }, grid: true))
            for group in groups {
                try input.increasing(group.rows, "position")
                try needsTwo(group.rows, "a profile")
                guard try group.rows.map({ try $0.number("position") }) == support else { throw group.rows[0].issue(.incomplete, "every profile needs the same sample positions", "position") }
                let data = try points(group.rows, "position", "amplitude").map { PlanPoint($0.x, $0.y + Double(group.lane) * spacing) }
                b.add(.lines([Layer.Line(id: group.name, points: data, paint: Paint(.area))]))
                for (row, p) in zip(group.rows, data) { b.item(row, x: at(p.x), y: at(p.y)) }
            }
            if let peak = try input.rows.map({ try $0.number("amplitude") }).max(), peak > spacing, groups.count > 1 {
                b.diagnose(.coincident, "amplitudes up to \(b.text(peak)) reach into the next lane")
            }
            return b.done()
        },
    ]

    static let cg08Finance: [String: Recipe] = [
        "indexed-series/bar/consecutive-period-change": { input in
            let stride = try input.number("stride")
            guard stride > 0 else { throw input.declaration("stride", "the stride is positive") }
            try input.increasing(input.rows, "period")
            for (a, c) in zip(input.rows, input.rows.dropFirst()) where !near(try c.number("period") - a.number("period"), stride, scale: try c.number("period")) {
                throw c.issue(.incomplete, "periods must follow each other in steps of \(input.format.string(stride))", "period")
            }
            var b = Builder(input, .categorical)
            b.note("Labels show the absolute difference from the previous period")
            let names = try input.rows.map { b.text(try $0.number("period")) }, values = try input.rows.map { try $0.number("value") }
            guard Set(names).count == names.count else { throw ChartIssue(.range, "the periods are too close to label apart", path: "/data") }
            let y = Builder.roomy(b.values(try input.text("unit"), values.min() ?? 0, values.max() ?? 0, zero: true), below: values.contains { $0 < 0 } ? 0.16 : 0, above: 0.16)
            b.panel(x: b.categories("period", names), y: y)
            b.add(.bars(zip(names, values).enumerated().map { Layer.Bar(id: "row\($0)", category: $1.0, start: 0, end: $1.1, paint: Paint(.area)) }, horizontal: false))
            b.add(zeroRule())
            b.add(.labels((1..<max(1, values.count)).map { i in
                Layer.Label(text: input.format.signed(values[i] - values[i - 1]), x: category(names[i]), y: at(values[i]), anchor: values[i] < 0 ? .below : .above, distance: 3, movable: false)
            }))
            for (i, row) in input.rows.enumerated() { b.item(row, x: category(names[i]), y: at(values[i]), extra: i == 0 ? nil : "change \(input.format.signed(values[i] - values[i - 1]))") }
            return b.done()
        },
        "indexed-series/difference/difference-area": { input in
            try input.increasing(input.rows, "x")
            try needsTwo(input.rows, "an area")
            let actual = try points(input.rows, "x", "actual"), target = try points(input.rows, "x", "reference")
            var b = Builder(input, .series)
            b.panel(x: try b.values("", actual.map(\.x), grid: false), y: try b.values(try input.text("unit"), (actual + target).map(\.y)))
            b.diagnose(.convention, "straight segments join the values; colour changes exactly where they cross")
            var above: [[Layer.Area.Sample]] = [], below: [[Layer.Area.Sample]] = []
            func add(_ a: (x: Double, v: Double, r: Double), _ c: (x: Double, v: Double, r: Double)) {
                let piece = [Layer.Area.Sample(x: a.x, low: min(a.v, a.r), high: max(a.v, a.r)), Layer.Area.Sample(x: c.x, low: min(c.v, c.r), high: max(c.v, c.r))]
                let sign = (a.v - a.r) + (c.v - c.r)
                if sign > 0 { above.append(piece) } else if sign < 0 { below.append(piece) }
            }
            for i in actual.indices.dropLast() {
                let a = (x: actual[i].x, v: actual[i].y, r: target[i].y), c = (x: actual[i + 1].x, v: actual[i + 1].y, r: target[i + 1].y)
                let da = a.v - a.r, dc = c.v - c.r
                if da * dc < 0 {
                    let t = da / (da - dc), v = a.v + t * (c.v - a.v)
                    let m = (x: a.x + t * (c.x - a.x), v: v, r: v)
                    add(a, m)
                    add(m, c)
                } else { add(a, c) }
            }
            b.add(.areas(above.enumerated().map { Layer.Area(id: "above\($0)", samples: $1, paint: Paint(.categorical(0), opacity: 0.45), key: "+") }
                         + below.enumerated().map { Layer.Area(id: "below\($0)", samples: $1, paint: Paint(.categorical(2), opacity: 0.45), key: "\u{2212}") }))
            if input.flag("showReference") { b.add(.lines([Layer.Line(id: "reference", points: target, paint: Paint(.label), stroke: .dashed)])) }
            b.add(.lines([Layer.Line(id: "actual", points: actual, paint: Paint(.label))]))
            b.legend = [LegendEntry(label: "Above reference", paint: Paint(.categorical(0), opacity: 0.45), swatch: .fill, key: "+"), LegendEntry(label: "Below reference", paint: Paint(.categorical(2), opacity: 0.45), swatch: .fill, key: "\u{2212}"),
                        LegendEntry(label: "Actual", paint: Paint(.label), swatch: .line(.theme))]
            if input.flag("showReference") { b.legend.append(LegendEntry(label: "Reference", paint: Paint(.label), swatch: .line(.dashed))) }
            for (row, p) in zip(input.rows, zip(actual, target)) { b.item(row, x: at(p.0.x), y: at(p.0.y), extra: "difference \(input.format.signed(p.0.y - p.1.y))") }
            return b.done()
        },
        "indexed-series/difference/forecast-interval-bands": { input in
            let reference = try input.number("reference")
            return try centerWithBand(input, center: "estimate", note: "\(try level(input)); reference \(input.format.string(reference))", opacity: 0.3, reference: reference, dashed: true)
        },
        "indexed-series/financial/ohlc-candlestick": { input in
            try input.unique("period")
            let order = try input.declaredList("sessionOrder")
            try input.covers(order, "sessionOrder", field: "period")
            for row in input.rows {
                let body = [try row.number("open"), try row.number("close")]
                guard try row.number("high") >= (body.max() ?? 0) else { throw row.issue(.range, "high must reach open and close", "high") }
                guard try row.number("low") <= (body.min() ?? 0) else { throw row.issue(.range, "low must reach open and close", "low") }
            }
            let inset = try input.points("candleWidthInset")
            var b = Builder(input, .interval)
            b.panel(x: b.categories("", order), y: try b.values(try input.text("unit"), try input.rows.flatMap { [try $0.number("low"), try $0.number("high")] }))
            b.legend = [LegendEntry(label: "Close above open", paint: Paint(.categorical(0)), swatch: .fill, key: "+"), LegendEntry(label: "Close below open", paint: Paint(.categorical(2)), swatch: .fill, key: "\u{2212}")]
            b.add(.rules(try input.rows.map { Layer.Rule(direction: .vertical, at: category(try $0.text("period")), from: try $0.number("low"), to: try $0.number("high"), paint: Paint(.label)) }))
            for row in input.rows {
                let name = try row.text("period"), open = try row.number("open"), close = try row.number("close")
                if open == close {
                    b.add(.cells([Layer.Cell(id: "row\(row.index)", x: category(name), y: at(close), width: .inset(inset), height: .points(2), paint: Paint(.label))]))
                } else {
                    b.add(.bars([Layer.Bar(id: "row\(row.index)", category: name, start: min(open, close), end: max(open, close), paint: Paint(.categorical(close > open ? 0 : 2)), width: .inset(inset), key: close > open ? "+" : "\u{2212}")], horizontal: false))
                }
            }
            for name in order { if let row = try input.rows.first(where: { try $0.text("period") == name }) { b.item(row, x: category(name), y: at(try row.number("close"))) } }
            return b.done()
        },
        "indexed-series/financial/renko-price-chart": { input in
            let size = try input.declaredNumber("brickSize")
            guard size > 0 else { throw input.declaration("brickSize", "a brick size is positive") }
            for (i, row) in input.rows.enumerated() {
                guard try row.integer("brick") == input.rows[0].integer("brick") + i else { throw row.issue(.order, "bricks must be numbered consecutively", "brick") }
                guard near(abs(try row.number("close") - row.number("open")), size, scale: try row.number("open")) else { throw row.issue(.range, "a brick must span exactly \(input.format.string(size))", "close") }
                if i > 0 {
                    let last = input.rows[i - 1], open = try row.number("open")
                    guard try open == last.number("close") || open == last.number("open") else { throw row.issue(.reference, "a brick must start at an edge of the previous brick", "open") }
                }
            }
            var b = Builder(input, .series)
            b.note("Brick size \(b.text(size)); reversal: \(try input.text("reversalRule")); price basis: \(try input.text("priceBasis")); the horizontal axis is not time")
            let first = try input.rows[0].integer("brick"), last = first + input.rows.count - 1
            b.panel(x: Axis("brick", .number(lower: Double(first) - 0.5, upper: Double(last) + 0.5), ticks: Ticks.integers(first, last, format: input.format)),
                    y: try b.values(try input.text("unit"), try input.rows.flatMap { [try $0.number("open"), try $0.number("close")] }))
            b.legend = [LegendEntry(label: "Rising", paint: Paint(.categorical(0)), swatch: .fill, key: "+"), LegendEntry(label: "Falling", paint: Paint(.categorical(2)), swatch: .fill, key: "\u{2212}")]
            b.add(.blocks(try input.rows.map {
                let x = try $0.number("brick"), open = try $0.number("open"), close = try $0.number("close")
                return Layer.Block(id: "row\($0.index)", x1: x - 0.5, x2: x + 0.5, y1: min(open, close), y2: max(open, close), paint: Paint(.categorical(close > open ? 0 : 2)), key: close > open ? "+" : "\u{2212}")
            }))
            for row in input.rows { b.item(row, x: at(try row.number("brick")), y: at((try row.number("open") + row.number("close")) / 2)) }
            return b.done()
        },
        "indexed-series/waterfall/waterfall-contributions": { input in
            if input.rows.contains(where: { $0.values["part"] != nil }) { return try waterfallOfParts(input) }
            try input.unique("step")
            var running: Double?
            for row in input.rows {
                let start = try row.number("start"), end = try row.number("end")
                switch try row.text("kind") {
                case "total":
                    guard start == 0 else { throw row.issue(.reference, "a total starts at zero", "start") }
                    if let running, !near(running, end, scale: end) { throw row.issue(.sum, "the total is \(input.format.string(end)), but the steps lead to \(input.format.string(running))", "end") }
                case "change":
                    guard near(start, running ?? start, scale: start) else { throw row.issue(.reference, "the step must start at \(input.format.string(running ?? start))", "start") }
                default: throw row.issue(.membership, "kind is total or change", "kind")
                }
                running = end
            }
            var b = Builder(input, .categorical)
            let names = try input.names("step")
            b.panel(x: b.categories("", names), y: try b.values(try input.text("unit"), try input.rows.flatMap { [try $0.number("start"), try $0.number("end")] }, zero: true))
            b.legend = [LegendEntry(label: "Increase", paint: Paint(.categorical(0)), swatch: .fill, key: "+"), LegendEntry(label: "Decrease", paint: Paint(.categorical(2)), swatch: .fill, key: "\u{2212}"), LegendEntry(label: "Total", paint: Paint(.categorical(1)), swatch: .fill, key: "=")]
            for row in input.rows {
                let start = try row.number("start"), end = try row.number("end"), total = try row.text("kind") == "total"
                if start == end { b.diagnose(.invisible, "\(try row.text("step")) is zero and has no bar") } else {
                    b.add(.bars([Layer.Bar(id: "row\(row.index)", category: try row.text("step"), start: min(start, end), end: max(start, end), paint: Paint(.categorical(total ? 1 : end > start ? 0 : 2)), key: total ? "=" : end > start ? "+" : "\u{2212}")], horizontal: false))
                }
                b.item(row, x: category(try row.text("step")), y: at(end), extra: total ? nil : "change \(input.format.signed(end - start))")
            }
            if input.flag("showZeroRule") { b.add(zeroRule()) }
            // The running total goes on from bar to bar. A step of zero has no bar, so the line crosses its place.
            b.add(.shapes(try zip(input.rows, input.rows.dropFirst()).enumerated().map { i, pair in
                func edge(_ row: Row) throws -> Double { try row.number("start") == row.number("end") ? 0 : 0.35 }
                let level = try pair.0.number("end"), from = Double(i) + (try edge(pair.0)), to = Double(i + 1) - (try edge(pair.1))
                return Layer.Shape(id: "connector\(i)", steps: Geometry.polyline([PlanPoint(from, level), PlanPoint(to, level)]), line: Paint(.muted), stroke: Stroke(width: 1, dash: [4, 3]))
            }))
            b.add(.labels(try input.rows.map { row in
                let start = try row.number("start"), end = try row.number("end")
                if start == end { return Layer.Label(text: b.text(0), x: category(try row.text("step")), y: at(end), anchor: .above, distance: 3) }
                return Layer.Label(text: try row.text("kind") == "total" ? b.text(end) : input.format.signed(end - start), x: category(try row.text("step")), y: at((start + end) / 2),
                                   paint: Paint(.contrast(on: .categorical(try row.text("kind") == "total" ? 1 : end > start ? 0 : 2))))
            }))
            return b.done()
        },
    ]

    /// Every step in its parts. The colour names the part, so the sign of a number says which way a step goes.
    private static func waterfallOfParts(_ input: Input) throws -> ChartPlan {
        var b = Builder(input, .categorical)
        let steps = try input.groups("step"), parts = try input.rows.reduce(into: [String]()) { out, row in
            if row.values["part"] != nil, case let name = try row.text("part"), !out.contains(name) { out.append(name) }
        }
        b.panel(x: b.categories("", steps.map(\.name)), y: try b.values(try input.text("unit"), try input.rows.flatMap { [try $0.number("start"), try $0.number("end")] }, zero: true))
        let slots = b.series(parts, as: .fill)
        if input.rows.contains(where: { $0.values["part"] == nil }) { b.legend.append(LegendEntry(label: "Total", paint: Paint(.muted), swatch: .fill, key: "=")) }
        var labels: [Layer.Label] = [], bars: [Layer.Bar] = []
        for step in steps {
            let isTotal = try step.rows[0].text("kind") == "total", bounds = try step.rows.flatMap { [try $0.number("start"), try $0.number("end")] }
            let first = try step.rows[0].number("start"), last = try step.rows[step.rows.count - 1].number("end"), high = bounds.max() ?? last
            for row in step.rows {
                let start = try row.number("start"), end = try row.number("end"), slot = try row.values["part"] == nil ? nil : slots[row.text("part")]
                let role: ColorRole = slot.map { .categorical($0) } ?? .muted, text = isTotal ? b.text(end - start) : input.format.signed(end - start)
                b.item(row, x: category(step.name), y: at(end), extra: isTotal ? nil : "change \(input.format.signed(end - start))")
                guard start != end else { b.diagnose(.invisible, "\(step.name)\(slot.map { ", " + parts[$0] } ?? "") is zero and has no bar"); continue }
                bars.append(Layer.Bar(id: "row\(row.index)", category: step.name, start: min(start, end), end: max(start, end), paint: Paint(role), key: slot.map { Builder.key($0) } ?? "="))
                labels.append(Layer.Label(text: text, x: category(step.name), y: at((start + end) / 2), paint: Paint(.contrast(on: role)),
                                          fit: step.rows.count > 1 ? PlanPoint(0.7, abs(end - start)) : nil))
            }
            // The whole step, where it is more than one number.
            if step.rows.count > 1 || first == last {
                labels.append(Layer.Label(text: isTotal || first == last ? b.text(last - (isTotal ? 0 : first)) : input.format.signed(last - first), x: category(step.name), y: at(high), anchor: .above, distance: 3))
            }
        }
        b.add(.bars(bars, horizontal: false))
        if input.flag("showZeroRule") { b.add(zeroRule()) }
        b.add(.shapes(try zip(steps, steps.dropFirst()).enumerated().map { i, pair in
            func edge(_ rows: [Row]) throws -> Double { try rows.allSatisfy { try $0.number("start") == $0.number("end") } ? 0 : 0.35 }
            let level = try pair.0.rows[pair.0.rows.count - 1].number("end"), from = Double(i) + (try edge(pair.0.rows)), to = Double(i + 1) - (try edge(pair.1.rows))
            return Layer.Shape(id: "connector\(i)", steps: Geometry.polyline([PlanPoint(from, level), PlanPoint(to, level)]), line: Paint(.muted), stroke: Stroke(width: 1, dash: [4, 3]))
        }))
        b.add(.labels(labels))
        return b.done()
    }

    static let cg08Time: [String: Recipe] = [
        "indexed-series/state-timing/state-timing-traces": { input in
            let groups = try input.groups("trace"), states = try input.names("state")
            var b = Builder(input, .series)
            let slots = b.series(states, as: .fill)
            b.note("Intervals include their start and exclude their end")
            b.panel(x: try b.values(try input.text("unit"), try input.rows.flatMap { [try $0.number("start"), try $0.number("end")] }), y: b.lanes("", groups.map(\.name)))
            for (lane, group) in groups.enumerated() {
                let sorted = try group.rows.sorted { try $0.number("start") < $1.number("start") }
                for row in sorted where try row.number("start") >= row.number("end") { throw row.issue(.range, "an interval must have a positive length", "end") }
                for (a, c) in zip(sorted, sorted.dropFirst()) where try c.number("start") < a.number("end") { throw c.issue(.geometry, "the interval overlaps row \(a.index)", "start") }
                let gaps = try zip(sorted, sorted.dropFirst()).filter { try $1.number("start") > $0.number("end") }.count
                if gaps > 0 { b.diagnose(.missing, "\(group.name) has \(gaps) interval\(gaps == 1 ? "" : "s") without a state") }
                let y = 0.0 - Double(lane)
                b.add(.blocks(try sorted.map {
                    let slot = slots[try $0.text("state")] ?? 0
                    return Layer.Block(id: "row\($0.index)", x1: try $0.number("start"), x2: try $0.number("end"), y1: y - 0.35, y2: y + 0.35, paint: Paint(.categorical(slot)), key: Builder.key(slot))
                }))
                for row in sorted { b.item(row, x: at((try row.number("start") + row.number("end")) / 2), y: at(y), extra: "duration \(b.text(try row.number("end") - row.number("start")))") }
            }
            return b.done()
        },
        "indexed-series/timeline/interval-timeline": { input in
            let time = try CivilTime(calendar: try input.text("calendar"), timeZone: try input.text("timeZone"))
            let spans = try dates(input, time)
            guard let low = spans.map(\.from).min(), let high = spans.map(\.to).max(), let from = spans.map(\.start).min(), let to = spans.map(\.end).max() else { throw ChartIssue(.incomplete, "no interval", path: "/data") }
            var b = Builder(input, .series)
            b.note("Dates are civil midnights in \(try input.text("timeZone"))")
            // One lane per row, so overlaps and repeated names stay visible.
            b.panel(x: Axis("", .number(lower: from, upper: to), ticks: try time.ticks(low, high), grid: input.flag("showGrid"), role: .dayLabel), y: b.lanes("", try input.rows.map { try $0.text("label") }))
            for (row, span) in zip(input.rows, spans) {
                let y = 0.0 - Double(row.index)
                b.add(.blocks([Layer.Block(id: "row\(row.index)", x1: span.start, x2: span.end, y1: y - 0.3, y2: y + 0.3, paint: Paint(.area))]))
                b.item("\(try row.text("label")), \(span.from.text) to \(span.to.text)", "\(b.text(((span.end - span.start) * 1000).rounded() / 1000)) days", x: at((span.start + span.end) / 2), y: at(y))
            }
            return b.done()
        },
        "indexed-series/timeline/ordered-event-timeline": { input in
            guard try input.text("domain") == "ordinal" else { throw ChartIssue(.unsupported, "only the ordinal domain is supported; the contract carries no dates", path: "/context/domain") }
            for (a, c) in zip(input.rows, input.rows.dropFirst()) where try c.number("index") < a.number("index") { throw c.issue(.order, "events must be sorted by index", "index") }
            var b = Builder(input, .series)
            b.note("Positions show order, not elapsed time")
            let xs = try input.rows.map { try $0.number("index") }
            // Ties climb in input order; neighbours alternate so their labels stay apart, over three heights when there are many.
            var heights: [Double] = []
            let levels = xs.count > 4 ? 3.0 : 2
            for (i, x) in xs.enumerated() {
                let tied = i > 0 && xs[i - 1] == x
                heights.append(i > 0 && (tied || heights[i - 1] < levels) ? heights[i - 1] + 1 : 1)
            }
            // With periods the outer events get more room, so that their labels fit above them instead of beside them, across the next line.
            let pad = max(input.rows[0].values["period"] == nil ? 0.5 : 0.75, ((xs.last ?? 0) - xs[0]) * 0.08)
            let ticks = Array(Set(xs)).sorted()
            let step = (ticks.count + 11) / 12
            // The contract names the periods, the earlier format only their order. Upright names need a line of width each.
            let periods = Dictionary(zip(xs, input.rows.map { $0.values["period"]?.stringValue })) { first, _ in first }
            let axis: [Tick] = periods.values.contains(nil)
                ? stride(from: 0, to: ticks.count, by: step).map { Tick(ticks[$0], b.text(ticks[$0])) }
                : stride(from: 0, to: ticks.count, by: (ticks.count + 29) / 30).map { Tick(ticks[$0], periods[ticks[$0]].flatMap(\.self) ?? "") }
            if !periods.values.contains(nil), ticks.count > 30 { b.diagnose(.invisible, "the axis names \(axis.count) of \(ticks.count) periods; the table has all") }
            // Sections span their periods above the events.
            var sections: [(name: String, from: Double, to: Double)] = []
            for (row, x) in zip(input.rows, xs) {
                guard let name = row.values["section"]?.stringValue else { continue }
                if sections.last?.name == name { sections[sections.count - 1].to = x } else { sections.append((name, x, x)) }
            }
            let head = (heights.max() ?? 1) + 0.8, top = sections.isEmpty ? head : head + 0.7
            b.panel(x: Axis(input.rows[0].values["period"] == nil ? "order" : "", .number(lower: xs[0] - pad, upper: (xs.last ?? 0) + pad), ticks: axis), y: b.frame(0, top))
            b.add(.rules(sections.map { Layer.Rule(direction: .horizontal, at: at(head), from: $0.from - 0.4, to: $0.to + 0.4, paint: Paint(.label)) }))
            b.add(.labels(sections.map {
                Layer.Label(text: $0.name, x: at(($0.from + $0.to) / 2), y: at(head), role: .legendLabel, anchor: .above, distance: 3, fit: PlanPoint($0.to - $0.from + 0.95, 1), movable: false)
            }))
            b.add(.rules(zip(xs, heights).map { Layer.Rule(direction: .vertical, at: at($0), from: 0, to: $1, paint: Paint(.muted), stroke: .hairline) }))
            b.add(zeroRule())
            b.add(.points(zip(xs, heights).enumerated().map { Layer.Point(id: "row\($0)", x: at($1.0), y: at($1.1), radius: 4, paint: Paint(.area)) }))
            b.add(.labels(try zip(input.rows, zip(xs, heights)).map { Layer.Label(text: try $0.text("label"), x: at($1.0), y: at($1.1), role: .nodeLabel, anchor: .above, distance: 5) }))
            for (row, p) in zip(input.rows, zip(xs, heights)) { b.item(row, x: at(p.0), y: at(p.1)) }
            return b.done()
        },
        "indexed-series/timeline/route-time-diagram": { input in
            let groups = try input.groups("trip")
            var b = Builder(input, .series)
            b.note("Route: \(try input.text("routeIdentity"))")
            let slots = b.series(groups.map(\.name), as: .line)
            b.panel(x: try b.values(try input.text("timeUnit"), try input.rows.map { try $0.number("minute") }), y: try b.values(try input.text("distanceUnit"), try input.rows.map { try $0.number("distance") }))
            for (name, rows) in groups {
                try input.increasing(rows, "minute")
                addSeries(&b, name, try points(rows, "minute", "distance"), slot: slots[name] ?? 0, markers: input.flag("showStops"))
                for row in rows { b.item(row, x: at(try row.number("minute")), y: at(try row.number("distance"))) }
            }
            return b.done()
        },
    ]

    // MARK: Shared

    static func facetedSeries(_ input: Input, filled: Bool) throws -> ChartPlan {
        let groups = try input.groups("panel"), base = try input.number("baseline")
        var b = Builder(input, .facets)
        b.note("Baseline \(b.text(base)) \(try input.text("unit")); all panels share both scales")
        b.panelColumns = columns(groups.count)
        let x = try b.values("", try input.rows.map { try $0.number("x") }, grid: false, count: 4)
        let y = try b.values(try input.text("unit"), try input.rows.map { try $0.number("y") } + [base])
        for (name, rows) in groups {
            try input.increasing(rows, "x")
            if filled { try needsTwo(rows, "an area") }
            let data = try points(rows, "x", "y")
            b.panel(name, x: x, y: y)
            if filled { b.add(.areas([Layer.Area(id: name, samples: band(data, base: base), paint: Paint(.area, opacity: 0.35))])) }
            b.add(zeroRule(at: base))
            b.add(.lines([Layer.Line(id: name, points: data, paint: Paint(.area))]))
            b.add(.points(markers(data, id: name)))
            for (row, p) in zip(rows, data) { b.item(row, x: at(p.x), y: at(p.y)) }
        }
        return b.done()
    }

    /// A curve whose rows without a value interrupt it.
    static func gapped(_ input: Input, filled: Bool) throws -> ChartPlan {
        try input.increasing(input.rows, "x")
        let observed = input.rows.compactMap { row in row.optional("y").map { (row, $0) } }
        guard !observed.isEmpty else { throw ChartIssue(.incomplete, "no observed value", path: "/data") }
        var b = Builder(input, .series)
        let stepped = input.choice("curve") == "step"
        if stepped { b.note("Each value holds until the next coordinate") }
        b.panel(x: try b.values(try input.text("xUnit"), try input.rows.map { try $0.number("x") }, grid: false),
                y: try b.values(try input.text("yUnit"), observed.map(\.1), zero: filled, grid: input.flag("grid")))
        var runs: [[PlanPoint]] = [[]]
        for row in input.rows {
            if let y = row.optional("y") { runs[runs.count - 1].append(PlanPoint(try row.number("x"), y)) } else { runs.append([]) }
        }
        runs.removeAll(where: \.isEmpty)
        b.diagnose(.missing, try input.rows.filter { $0.optional("y") == nil }.map { b.text(try $0.number("x")) }, "no observation, drawn as a gap at")
        let paths = runs.filter { $0.count > 1 }.map { stepped ? steps($0) : $0 }
        if filled { b.add(.areas(paths.enumerated().map { Layer.Area(id: "run\($0)", samples: band($1), paint: Paint(.area, opacity: 0.3)) })) }
        b.add(.lines(paths.enumerated().map { Layer.Line(id: "run\($0)", points: $1, paint: Paint(.area)) }))
        if filled {
            // A single observation has no width, so a stem shows it.
            b.add(.rules(runs.filter { $0.count == 1 }.map { Layer.Rule(direction: .vertical, at: at($0[0].x), from: 0, to: $0[0].y, paint: Paint(.area)) }))
            b.add(zeroRule())
        }
        b.add(.points(markers((observed.count <= 60 ? runs : runs.filter { $0.count == 1 }).flatMap(\.self), id: "observed")))
        for (row, y) in observed { b.item(row, x: at(try row.number("x")), y: at(y)) }
        if input.choice("orientation") == "vertical" { b.turnDown() }
        return b.done()
    }
}
