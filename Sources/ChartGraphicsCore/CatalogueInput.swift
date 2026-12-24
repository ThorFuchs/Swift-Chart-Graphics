// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Requests in the format of Swift-Diagram-Catalog, for the profiles whose planner reads another shape of row.
/// Each entry adds the fields that the planner reads. The caller's own fields stay, and the table shows only those.
enum CatalogueInput {
    typealias Translation = @Sendable (inout Input) throws -> Void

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
    ]

    /// Parts with a parent and, on the leaves, a value. The planner reads one root and the depth and weight of every node.
    private static func hierarchy(_ input: inout Input) throws {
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
