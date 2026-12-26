// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Requests in the format of Swift-Diagram-Catalog, for the profiles whose planner reads another shape of row.
/// Each entry adds the fields that the planner reads. The caller's own fields stay, and the table shows only those.
/// What has to be laid out first is in `CatalogueLayout`.
enum CatalogueInput {
    typealias Translation = @Sendable (inout Input) throws -> Void

    /// What the planner states about the chart. The earlier formats ask the caller for these words, the catalogue does not.
    static let constants: [String: [String: String]] = [
        "sample-populations/histogram/empirical-cdf": ["weightPolicy": "one row one observation"],
        "keyed-measures/composition/radial-part-to-whole": ["order": "declared input order"],
        "keyed-measures/unit-subset/count-proportion-unit-strip": ["placement": "deterministic illustrative layout"],
        "keyed-measures/seat-layout/semicircular-seat-map": ["layout": "rows of a semicircle", "ordering": "groups from left to right"],
        "keyed-measures/unit/waffle-composition": ["allocation": "largest remainder", "rounding": "to whole cells"],
        "indexed-series/directional/directional-line-profile": ["bearingConvention": "north clockwise degrees", "missingPolicy": "the line is interrupted"],
        "indexed-series/model-diagnostic/roc-curve": ["thresholdOrder": "descending"],
        "indexed-series/rank-change/rank-bump-series": ["stageOrder": "ascending"],
        "indexed-series/rank-frames/ranked-bar-sequence": ["frameSemantics": "ordered snapshots", "missingPolicy": "complete identity set", "tiePolicy": "identity ascending"],
        "indexed-series/signal-ridge/ordered-signal-ridgeline": ["offsetPolicy": "common-additive-baseline"],
        "fields/field-raster/categorical-field-raster": ["classification": "nearest sample"],
        "fields/planar-path/planar-route-paths": ["frame": "cartesian"],
        "fields/tessellation/group-convex-hull": ["metric": "planar"],
        "graphs/network/arc-network": ["layout": "ordinal endpoints"],
        "graphs/network/directed-network": ["layout": "columns from left to right; only arrows of a circle run back"],
        "graphs/network/weighted-adjacency-matrix": ["selfEdgePolicy": "allowed"],
        "trees/hierarchy-layout/treemap": ["layout": "squarified", "paddingPolicy": "none"],
        "trees/hierarchy-layout/icicle": ["layout": "partition in input order"],
        "trees/hierarchy-layout/weighted-packed-containment": ["layout": "packed circles"],
        "trees/tree/cluster-dendrogram": ["layout": "aligned-leaf", "branchMeaning": "none"],
    ]

    /// The bounds of the pieces of a waterfall whose steps have several parts. They lie one after another in the order of the rows.
    private static func waterfallParts(_ input: inout Input) throws {
        try input.unique("step", "part")
        var running: Double?, sums: [String: Double] = [:], seen: Set<String> = [], from = 0
        while from < input.rows.count {
            let step = try input.rows[from].text("step"), kind = try input.rows[from].text("kind")
            var to = from
            while to < input.rows.count, try input.rows[to].text("step") == step { to += 1 }
            guard seen.insert(step).inserted else { throw input.rows[from].issue(.order, "the parts of a step follow each other", "step") }
            let isFirst = from == 0, whole = to - from == 1 && input.rows[from].values["part"] == nil
            var at = kind == "total" ? 0 : running ?? 0, sign = 0.0, listed: Set<String> = []
            for i in from..<to {
                let row = input.rows[i], value = row.optional("value")
                guard try row.text("kind") == kind else { throw row.issue(.reference, "one step is either a change or a total", "kind") }
                let part = row.values["part"]?.stringValue
                guard part != nil || (whole && kind == "total" && !isFirst) else { throw row.issue(.incomplete, "every row names its part, except a total of all parts", "part") }
                var size = 0.0
                if kind == "total", !isFirst {
                    if let value { throw row.issue(.reference, "only a total in the first step has values; this one is \(input.format.string(part.map { sums[$0] ?? 0 } ?? running ?? value))", "value") }
                    size = part.map { sums[$0] ?? 0 } ?? running ?? 0
                    if part != nil, size < 0 { throw row.issue(.range, "the part is below zero here; write the total without parts", "part") }
                } else {
                    guard let value else { throw row.issue(.incomplete, kind == "total" ? "the first total needs a value for every part" : "a change needs a value", "value") }
                    if kind == "total", value < 0 { throw row.issue(.range, "a part of a total is not below zero", "value") }
                    // Up and down in one step would lie over each other.
                    guard value * sign >= 0 else { throw row.issue(.range, "the parts of one step all add or all take away; make it two steps", "value") }
                    if value != 0 { sign = value }
                    size = value
                    if let part { sums[part] = try input.finite((sums[part] ?? 0) + value, "the sum of a part") }
                }
                if let part { listed.insert(part) }
                input.rows[i].values["start"] = .number(at)
                at = try input.finite(at + size, "the running total")
                input.rows[i].values["end"] = .number(at)
            }
            if kind == "total", !isFirst, !whole, let missing = sums.keys.sorted().first(where: { sums[$0] != 0 && !listed.contains($0) }) {
                throw input.rows[from].issue(.sum, "the total leaves out \(missing)", "part")
            }
            // The noise of adding the parts in another order.
            if kind == "total", !isFirst, let running { (at, input.rows[to - 1].values["end"]) = (running, .number(running)) }
            (running, from) = (at, to)
        }
    }

    static let translations: [String: Translation] = [
        "keyed-measures/gauge/bounded-value-gauge": { input in
            let lower = try input.number("minimum"), upper = try input.number("maximum")
            guard lower < upper else { throw input.declaration("maximum", "the scale must end above its start") }
            for i in input.rows.indices {
                let value = try input.rows[i].number("value")
                guard (lower...upper).contains(value) else { throw input.rows[i].issue(.range, "the value is not on the scale", "value") }
                input.rows[i].values["name"] = input.rows[i].values["label"]
                input.rows[i].values["lower"] = .number(lower)
                input.rows[i].values["upper"] = .number(upper)
            }
            input.context["overflowPolicy"] = "reject"
            let ends = input.context["zones"]?.arrayValue?.compactMap { $0["upTo"]?.numberValue } ?? []
            guard !ends.isEmpty else { return }
            guard zip([lower] + ends, ends).allSatisfy({ $0 < $1 }), ends.last == upper else {
                throw input.declaration("zones", "zones end one after another, the last one at the end of the scale")
            }
        },
        "keyed-measures/gauge/concentric-progress-rings": { input in
            try input.unique("category")
            for i in input.rows.indices {
                guard try input.rows[i].number("value") <= input.rows[i].number("maximum") else {
                    throw input.rows[i].issue(.range, "the value is above its maximum", "value")
                }
                input.rows[i].values["name"] = input.rows[i].values["category"]
                input.rows[i].values["lower"] = 0
                input.rows[i].values["upper"] = input.rows[i].values["maximum"]
            }
            input.context["overflowPolicy"] = "reject"
        },
        "multivariate-observations/scatter/image-scatter": { input in
            let names = (input.context["pictures"]?.arrayValue ?? []).compactMap { $0["picture"]?.stringValue }
            guard Set(names).count == names.count else { throw input.declaration("pictures", "a picture is listed once") }
            for row in input.rows where !names.contains(try row.text("asset")) {
                throw row.issue(.reference, "the picture is not listed in context.pictures", "asset")
            }
            let sizes = Dictionary(uniqueKeysWithValues: zip(names, (input.context["pictures"]?.arrayValue ?? []).map { $0["image"]?.stringValue?.utf8.count ?? 0 }))
            let total = try input.rows.reduce(0) { $0 + (sizes[try $1.text("asset")] ?? 0) }
            guard total <= 3_000_000 else {
                throw ChartIssue(.limit, "the drawn pictures take \(total) characters together; at most 3000000 are allowed", path: "/context/pictures")
            }
            input.context["assetPolicy"] = "host-local-only"
        },
        "trees/hierarchy-layout/radial-hierarchy": hierarchy,
        "indexed-series/state-timing/state-timing-traces": stateChanges,
        "indexed-series/timeline/ordered-event-timeline": periods,
        "trees/hierarchy-layout/treemap": CatalogueLayout.treemap,
        "trees/hierarchy-layout/icicle": CatalogueLayout.icicle,
        "trees/hierarchy-layout/weighted-packed-containment": CatalogueLayout.circles,
        "trees/tree/cluster-dendrogram": CatalogueLayout.dendrogram,
        "graphs/network/directed-network": CatalogueLayout.columns,
        "keyed-measures/seat-layout/semicircular-seat-map": CatalogueLayout.seats,
        "graphs/network/arc-network": { input in
            let place = Dictionary(uniqueKeysWithValues: try input.list("nodeOrder").enumerated().map { ($1, Double($0)) })
            for i in input.rows.indices {
                let row = input.rows[i], source = try row.text("source"), target = try row.text("target")
                guard let a = place[source] else { throw row.issue(.order, "'\(source)' is not in nodeOrder", "source") }
                guard let b = place[target] else { throw row.issue(.order, "'\(target)' is not in nodeOrder", "target") }
                guard a != b else { throw row.issue(.unsupported, "a self loop has no arc", "target") }
                (input.rows[i].values["a"], input.rows[i].values["b"]) = (.number(a), .number(b))
            }
        },
        "indexed-series/area/streamgraph": { input in
            let order = try input.list("seriesOrder")
            try input.covers(order, "seriesOrder", field: "series")
            let groups = Dictionary(uniqueKeysWithValues: try input.groups("series").map { ($0.name, $0.rows) })
            input.rows = order.flatMap { groups[$0] ?? [] }
        },
        "indexed-series/area/rank-ribbon": { input in
            // From the baseline up: the smallest amount first. Of equal ones the first series lies above.
            try input.unique("series", "x")
            let series = try input.names("series")
            for (x, places) in Dictionary(grouping: input.rows.indices, by: { input.rows[$0].optional("x") ?? 0 }).sorted(by: { $0.key < $1.key }) {
                guard places.count == series.count else {
                    let present = Set(try places.map { try input.rows[$0].text("series") }), gap = series.first { !present.contains($0) } ?? ""
                    throw ChartIssue(.incomplete, "'\(gap)' has no value at \(input.format.exact(x)); a missing value is not zero", path: "/data", identity: gap)
                }
                var sum = 0.0
                for i in try places.sorted(by: { a, b in
                    let (u, v) = (try input.rows[a].number("value"), try input.rows[b].number("value"))
                    return u != v ? u < v : (series.firstIndex(of: try input.rows[a].text("series")) ?? 0) > (series.firstIndex(of: try input.rows[b].text("series")) ?? 0)
                }) {
                    input.rows[i].values["lower"] = .number(sum)
                    sum = try input.finite(sum + input.rows[i].number("value"), "the sum of the ribbons")
                    input.rows[i].values["upper"] = .number(sum)
                }
            }
        },
        "indexed-series/directional/directional-line-profile": { input in
            input.rows = try input.rows.sorted { try $0.number("bearing") < $1.number("bearing") }
        },
        "indexed-series/waterfall/waterfall-contributions": { input in
            if input.rows.contains(where: { $0.values["part"] != nil }) { return try waterfallParts(&input) }
            var running: Double?
            for i in input.rows.indices {
                let row = input.rows[i], value = row.optional("value")
                if try row.text("kind") == "total" {
                    if let value, i > 0 { throw row.issue(.reference, "only a total in the first row has a value; this one is \(input.format.string(running ?? value))", "value") }
                    guard let end = value ?? running else { throw row.issue(.incomplete, "the first total needs a value", "value") }
                    (input.rows[i].values["start"], running) = (0, end)
                } else {
                    guard let value else { throw row.issue(.incomplete, "a change needs a value", "value") }
                    input.rows[i].values["start"] = .number(running ?? 0)
                    running = try input.finite((running ?? 0) + value, "the running total")
                }
                input.rows[i].values["end"] = .number(running ?? 0)
            }
        },
        "keyed-measures/marimekko/marimekko": { input in
            try input.unique("group", "component")
            let groups = try input.groups("group"), parts = Dictionary(uniqueKeysWithValues: try input.names("component").enumerated().map { ($1, $0) })
            let totals = try groups.map { try input.finite($0.rows.reduce(0) { $0 + (try $1.number("value")) }, "the amount of a group") }
            if let i = totals.firstIndex(of: 0) { throw groups[i].rows[0].issue(.sum, "'\(groups[i].name)' needs an amount above zero", "value") }
            let all = try input.finite(totals.reduce(0, +), "the total")
            var before = 0.0
            for (group, total) in zip(groups, totals) {
                var sum = 0.0
                for row in try group.rows.sorted(by: { (parts[try $0.text("component")] ?? 0) < (parts[try $1.text("component")] ?? 0) }) {
                    let next = sum + (try row.number("value"))
                    for (name, value) in [("x1", before / all), ("x2", (before + total) / all), ("y1", sum / total), ("y2", min(1, next / total))] {
                        input.rows[row.index].values[name] = .number(min(1, value))
                    }
                    sum = next
                }
                before += total
            }
        },
        "keyed-measures/polar-area/radial-rose-area": { input in
            let place = Dictionary(uniqueKeysWithValues: try input.list("sectorOrder").enumerated().map { ($1, $0) })
            for i in input.rows.indices { input.rows[i].values["sector"] = place[try input.rows[i].text("category")].map { .number(Double($0)) } ?? 0 }
        },
        "keyed-measures/unit/waffle-composition": { input in
            try input.unique("component")
            let columns = Int(try input.setting("columns")), cells = columns * Int(try input.setting("rows"))
            let values = try input.rows.map { try $0.number("value") }, total = try input.finite(values.reduce(0, +), "the total")
            guard total > 0 else { throw ChartIssue(.sum, "a whole needs a positive total", path: "/data") }
            let shares = largestRemainder(values, of: cells), names = try input.rows.map { try $0.text("component") }
            let unseen = names.indices.filter { shares[$0] == 0 }.map { names[$0] }
            if !unseen.isEmpty { input.notices.append(ChartDiagnostic(kind: .invisible, message: "too small for a cell: \(unseen.joined(separator: ", "))")) }
            input.rows = zip(names, shares).flatMap { Array(repeating: $0, count: $1) }.enumerated().map { i, name in
                Row(index: i, values: ["component": .string(name), "column": .number(Double(i % columns)), "row": .number(Double(i / columns))])
            }
        },
        "multivariate-observations/parallel-coordinates/parallel-coordinate-profile": axes,
        "multivariate-observations/radar/radar-profile": axes,
        "multivariate-observations/scatter/bounded-observation-zones": { input in
            let zone = input.context["zone"]
            input.context["zone"] = .array(["xFrom", "yFrom", "xTo", "yTo"].compactMap { zone?[$0] })
        },
    ]

    /// Whole parts of `count` in proportion to the values. The largest remainders get what is left, of equal ones the first.
    static func largestRemainder(_ values: [Double], of count: Int) -> [Int] {
        let total = values.reduce(0, +)
        guard total > 0 else { return values.map { _ in 0 } }
        let exact = values.map { $0 / total * Double(count) }
        var out = exact.map { Int($0.rounded(.down)) }
        let left = count - out.reduce(0, +)
        for i in exact.indices.sorted(by: { a, b in
            let (u, v) = (exact[a] - exact[a].rounded(.down), exact[b] - exact[b].rounded(.down))
            return u != v ? u > v : a < b
        }).prefix(max(0, left)) { out[i] += 1 }
        return out
    }

    /// The planner reads the place of an axis in the declared order.
    private static func axes(_ input: inout Input) throws {
        let place = Dictionary(uniqueKeysWithValues: try input.list("axisOrder").enumerated().map { ($1, $0) })
        for i in input.rows.indices {
            let name = try input.rows[i].text("axis")
            guard let axis = place[name] else { throw input.rows[i].issue(.order, "'\(name)' is not in axisOrder", "axis") }
            input.rows[i].values["axis"] = .number(Double(axis))
        }
    }

    /// Parts with a parent and, on the leaves, a value. The planner reads one root and the depth and weight of every node.
    static func hierarchy(_ input: inout Input) throws {
        try input.unique("node")
        let names = try input.rows.map { try $0.text("node") }
        let index = Dictionary(uniqueKeysWithValues: zip(names, names.indices))
        var parents = [Int?](), children = [[Int]](repeating: [], count: names.count)
        for (i, row) in input.rows.enumerated() {
            guard let name = row.values["parent"]?.stringValue else { parents.append(nil); continue }
            guard let parent = index[name] else { throw row.issue(.reference, "the parent '\(name)' does not exist", "parent") }
            parents.append(parent)
            children[parent].append(i)
        }
        let tops = parents.indices.filter { parents[$0] == nil }
        // From the top down. A part that is never reached belongs to a circle of parents.
        var order = tops, depth = [Int](repeating: 0, count: names.count), next = 0
        while next < order.count {
            for child in children[order[next]] {
                depth[child] = depth[order[next]] + 1
                order.append(child)
            }
            next += 1
        }
        if let lost = Set(names.indices).subtracting(order).min() {
            throw input.rows[lost].issue(.reference, "the part is its own ancestor", "parent")
        }
        var weight = [Double](repeating: 0, count: names.count)
        for i in order.reversed() {
            let value = input.rows[i].optional("value")
            guard (value == nil) != children[i].isEmpty else {
                throw input.rows[i].issue(.incomplete, children[i].isEmpty ? "a part without parts of its own needs a value" : "a part with parts of its own has no value", "value")
            }
            weight[i] = try value ?? input.finite(children[i].reduce(0) { $0 + weight[$1] }, "the sum of the parts")
        }
        // Several parts on the inner ring get a common centre, which carries the unit.
        let unit = try input.text("unit"), sentinel = ""
        var centre: String?
        if tops.count > 1 {
            var name = unit
            while index[name] != nil { name += ", total" }
            centre = name
        }
        for i in input.rows.indices {
            input.rows[i].values["parent"] = .string(parents[i].map { names[$0] } ?? centre ?? sentinel)
            input.rows[i].values["depth"] = .number(Double(depth[i] + (centre == nil ? 0 : 1)))
            input.rows[i].values["weight"] = .number(weight[i])
        }
        if let centre {
            let total = try input.finite(tops.reduce(0) { $0 + weight[$1] }, "the sum of the parts")
            input.rows.append(Row(index: input.rows.count, values: ["node": .string(centre), "parent": .string(sentinel), "depth": 0, "weight": .number(total)]))
        }
        input.context["rootSentinel"] = .string(sentinel)
        input.context["weightUnit"] = .string(unit)
    }

    /// Changes of a signal. The planner reads intervals: a state lasts until the next change, the last one until the end of the drawing.
    private static func stateChanges(_ input: inout Input) throws {
        let groups = try input.groups("signal"), times = try input.rows.map { try $0.number("time") }
        guard let first = times.min(), let last = times.max() else { return }
        let end = input.context["end"]?.numberValue ?? last
        var intervals: [Row] = [], unseen: [String] = []
        for (signal, rows) in groups {
            if let start = rows.first, try !rows.contains(where: { try $0.number("time") == first }) { throw start.issue(.incomplete, "the signal has no state from the first moment on", "time") }
            for (i, row) in rows.enumerated() {
                let time = try row.number("time")
                guard time <= end else { throw row.issue(.range, "the change is after the end", "time") }
                var until = end
                if i + 1 < rows.count {
                    until = try rows[i + 1].number("time")
                    guard until != time else { throw rows[i + 1].issue(.duplicate, "the signal changes twice at one time", "time") }
                    guard until > time else { throw rows[i + 1].issue(.order, "the changes of a signal must be in order of time", "time") }
                }
                guard until > time else { unseen.append("\(signal) \(try row.text("state"))"); continue }
                var interval = row
                interval.values["trace"] = .string(signal)
                interval.values["start"] = .number(time)
                interval.values["end"] = .number(until)
                intervals.append(interval)
            }
        }
        guard !intervals.isEmpty else { throw ChartIssue(.incomplete, "no state lasts; give the end of the drawing", path: "/context/end") }
        if !unseen.isEmpty {
            input.notices.append(ChartDiagnostic(kind: .invisible, message: "no length, because the drawing ends with the change: \(unseen.joined(separator: ", "))"))
        }
        input.rows = intervals
    }

    /// Events in periods. The planner reads a position and a label. The period and the section stay in the row.
    private static func periods(_ input: inout Input) throws {
        var seen: [String: Set<String>] = [:], sections: Set<String> = [], position = 0
        var before: (period: String, section: String?)?
        let sectioned = input.rows.first?.values["section"] != nil
        for i in input.rows.indices {
            let row = input.rows[i], period = try row.text("period"), event = try row.text("event"), section = row.values["section"]?.stringValue
            guard (section != nil) == sectioned else { throw row.issue(.incomplete, "either every event has a section or none has", "section") }
            if let section, section != before?.section, !sections.insert(section).inserted {
                throw row.issue(.order, "the periods of a section must follow one another", "section")
            }
            if period != before?.period {
                guard seen[period] == nil else { throw row.issue(.order, "the events of a period must follow one another", "period") }
                position += 1
            }
            guard seen[period, default: []].insert(event).inserted else { throw row.issue(.duplicate, "the period has this event already", "event") }
            before = (period, section)
            input.rows[i].values["index"] = .number(Double(position))
            input.rows[i].values["label"] = .string(event)
        }
        input.context["domain"] = "ordinal"
    }
}
