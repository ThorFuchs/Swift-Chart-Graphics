// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Nested sectors, a gauge and progress rings. All three divide a circle by supplied numbers only.
extension Planner {
    /// Where a value stands between its bounds, and what is said about a value beyond them.
    struct Progress { let row: Row; let name: String; let lower: Double; let upper: Double; let share: Double; let beyond: String? }

    static func progress(_ input: Input, _ row: Row) throws -> Progress {
        let value = try row.number("value"), lower = try row.number("lower"), upper = try row.number("upper")
        guard lower < upper else { throw row.issue(.range, "lower must be below upper", "upper") }
        let beyond = value < lower ? "below the lower bound" : value > upper ? "above the upper bound" : nil
        if let beyond, try input.text("overflowPolicy") == "reject" { throw row.issue(.range, "the value is \(beyond)", "value") }
        let span = try input.finite(upper - lower, "the distance of the bounds")
        return Progress(row: row, name: try row.text("name"), lower: lower, upper: upper, share: min(1, max(0, (value - lower) / span)), beyond: beyond)
    }

    /// Reports what the arc cannot show: a value at the lower bound has none, a value beyond a bound ends at it.
    static func progressLimits(_ b: inout Builder, _ all: [Progress]) {
        b.diagnose(.invisible, all.filter { $0.share == 0 }.map(\.name), "no arc, because the value does not exceed the lower bound")
        for p in all { if let beyond = p.beyond { b.diagnose(.comparability, "\(p.name) is \(beyond); the arc ends at the bound") } }
    }

    static let gaugeSweep = 270.0

    static let cg17: [String: Recipe] = [
        "trees/hierarchy-layout/radial-hierarchy": { input in
            let nodes = try tree(input)
            let levels = (nodes.map(\.depth).max() ?? 0) + 1
            guard levels <= 8 else { throw ChartIssue(.limit, "\(levels) levels; at most 8 stay legible", path: "/data") }
            guard let root = nodes.firstIndex(where: { $0.parent == nil }) else { throw ChartIssue(.reference, "no root", path: "/data") }
            // Bearings of every node: children follow each other inside their parent, in input order.
            var spans = [(from: Double, to: Double)](repeating: (0, 360), count: nodes.count)
            var branch = [Int?](repeating: nil, count: nodes.count)
            for i in nodes.indices.sorted(by: { (nodes[$0].depth, $0) < (nodes[$1].depth, $1) }) {
                let turn = spans[i].to - spans[i].from
                var before = 0.0
                for (n, c) in nodes[i].children.enumerated() {
                    let after = before + nodes[c].weight
                    let end = n == nodes[i].children.count - 1 ? spans[i].to : spans[i].from + turn * after / nodes[i].weight
                    spans[c] = (spans[i].from + turn * before / nodes[i].weight, end)
                    branch[c] = i == root ? n : branch[i]
                    before = after
                }
            }
            // A colour per main branch, as far as the palette goes. Otherwise leaves and inner nodes differ, as in the other hierarchies.
            let colored = (2...3).contains(nodes[root].children.count)
            func paint(_ i: Int) -> Paint {
                if colored, let slot = branch[i] { return Paint(.categorical(slot)) }
                return i == root && nodes.count > 1 ? Paint(.missing) : nodePaint(nodes[i])
            }
            // The radius of the root's disc is half the width of a ring, because the rings need the room for names.
            let hub = levels == 1 ? 1 : 0.5 / (Double(levels) - 0.5), width = (1 - hub) / Double(max(1, levels - 1))
            func radii(_ i: Int) -> (inner: Double, outer: Double) {
                let depth = Double(nodes[i].depth)
                return i == root ? (0, hub) : (hub + (depth - 1) * width, hub + depth * width)
            }
            var b = Builder(input, .polar)
            b.note("The angle shows the share of \(try input.text("weightUnit")) within the whole; the ring is the level, and its area has no meaning")
            b.panel(x: b.frame(-1, 1), y: b.frame(-1, 1), equalUnits: true)
            b.add(.shapes(nodes.indices.map { i in
                Layer.Shape(id: "row\(i)", steps: Geometry.wedge(from: spans[i].from, to: spans[i].to, inner: radii(i).inner, outer: radii(i).outer), fill: paint(i), line: Paint(.background))
            }))
            let places = nodes.indices.map { i in
                i == root ? PlanPoint(0, 0) : Geometry.polar((spans[i].from + spans[i].to) / 2, (radii(i).inner + radii(i).outer) / 2)
            }
            // High enough for one line of 12 pt text from a radius of 90 pt on.
            // With more levels the rings are too narrow for names in such a small chart anyway, so the line is one for a radius of 125 pt.
            let line = levels > 3 ? 0.125 : 0.2
            b.add(.labels(nodes.indices.map { i in
                let room = Geometry.room(from: spans[i].from, to: spans[i].to, inner: radii(i).inner, outer: radii(i).outer, at: places[i], height: line)
                return Layer.Label(text: nodes[i].name, x: at(places[i].x), y: at(places[i].y), role: .nodeLabel, paint: Paint(.contrast(on: paint(i).role)), fit: PlanPoint(room, line))
            }))
            treeItems(&b, nodes) { places[$0] }
            return b.done()
        },
        "keyed-measures/gauge/bounded-value-gauge": { input in
            guard input.rows.count == 1 else { throw input.rows[1].issue(.limit, "a gauge shows one value; use progress rings for several") }
            let p = try progress(input, input.rows[0]), unit = try input.text("unit")
            let start = -gaugeSweep / 2
            var b = Builder(input, .polar)
            b.note("The arc runs clockwise from \(b.exact(p.lower)) to \(b.exact(p.upper)) \(unit)")
            // The zones follow each other from the lower bound to the upper one. Their limits stand outside the arc.
            let ends = input.context["zones"]?.arrayValue?.compactMap { $0["upTo"]?.numberValue } ?? [], limits = Array(ends.dropLast())
            func bearing(_ value: Double) -> Double { start + gaugeSweep * (value - p.lower) / (p.upper - p.lower) }
            let width = limits.isEmpty ? 1.02 : 1.5, top = limits.isEmpty ? 1.02 : 1.25
            b.panel(x: b.frame(-width, width), y: b.frame(-0.95, top), equalUnits: true)
            b.add(.shapes([Layer.Shape(id: "ring", steps: Geometry.wedge(from: start, to: -start, inner: 0.76, outer: 1), fill: Paint(.missing))]))
            if p.share > 0 {
                b.add(.shapes([Layer.Shape(id: "row0", steps: Geometry.wedge(from: start, to: start + gaugeSweep * p.share, inner: 0.76, outer: 1), fill: Paint(.area))]))
            }
            if !limits.isEmpty {
                b.note("Marks at the limits of the zones")
                func marks(_ name: String, _ inner: Double, _ outer: Double, _ paint: Paint, _ stroke: Stroke) -> Layer {
                    .shapes(limits.enumerated().map { i, limit in
                        let steps = Geometry.polyline([Geometry.polar(bearing(limit), inner), Geometry.polar(bearing(limit), outer)])
                        return Layer.Shape(id: "\(name)\(i)", steps: steps, line: paint, stroke: stroke)
                    })
                }
                b.add(marks("gap", 0.76, 1, Paint(.background), Stroke(width: 2)))
                b.add(marks("zone", 1.01, 1.07, Paint(.label), .theme))
                b.add(.labels(limits.map { limit in
                    let place = Geometry.polar(bearing(limit), 1.08)
                    let anchor: Layer.Label.Anchor = abs(place.x) < 0.2 ? .above : place.x < 0 ? .leading : .trailing
                    return Layer.Label(text: b.exact(limit), x: at(place.x), y: at(place.y), anchor: anchor, distance: 3, movable: false)
                }))
            }
            let end = Geometry.polar(-start, 0.88)
            b.add(.labels([
                Layer.Label(text: b.exact(try p.row.number("value")), x: at(0), y: at(0.06), role: .chartTitle, fit: PlanPoint(1.4, 0.4)),
                Layer.Label(text: unit, x: at(0), y: at(-0.12), fit: PlanPoint(1.4, 0.3)),
                Layer.Label(text: p.name, x: at(0), y: at(-0.3), role: .nodeLabel, fit: PlanPoint(1.2, 0.3)),
                Layer.Label(text: b.exact(p.lower), x: at(-end.x), y: at(end.y - 0.09), anchor: .below, distance: 3, movable: false),
                Layer.Label(text: b.exact(p.upper), x: at(end.x), y: at(end.y - 0.09), anchor: .below, distance: 3, movable: false),
            ]))
            progressLimits(&b, [p])
            let middle = Geometry.polar(start + gaugeSweep * p.share / 2, 0.88)
            let value = try p.row.number("value"), zone = ends.firstIndex { value <= $0 }
            let place = zone.map { ", in the zone from \(b.exact($0 == 0 ? p.lower : ends[$0 - 1])) to \(b.exact(ends[$0]))" } ?? ""
            b.item(p.row, x: at(middle.x), y: at(middle.y), extra: "\(b.text(p.share * 100)) % of the range" + place + (p.beyond.map { ", " + $0 } ?? ""))
            return b.done()
        },
        "keyed-measures/gauge/concentric-progress-rings": { input in
            try input.unique("name")
            guard input.rows.count <= 8 else { throw ChartIssue(.limit, "\(input.rows.count) rings; at most 8 stay legible", path: "/data") }
            let all = try input.rows.map { try progress(input, $0) }
            // Rings of equal width, the first one outside. The free quarter holds the names.
            // Many rings also use the middle, and a note of one line leaves them more height.
            let many = all.count > 6, step = (many ? 0.96 : 0.78) / Double(max(3, all.count))
            var b = Builder(input, .polar)
            b.note(many ? "Three quarters of a turn are 100 %; compare angles, not arc lengths"
                : "Three quarters of a turn are 100 % of the own range of each ring; compare angles, not arc lengths")
            b.panel(x: b.frame(-1.02, 1.02), y: b.frame(-1.02, 1.02), equalUnits: true)
            for (i, p) in all.enumerated() {
                let outer = 1 - Double(i) * step, inner = outer - step * 0.72
                b.add(.shapes([Layer.Shape(id: "ring\(i)", steps: Geometry.wedge(from: 0, to: gaugeSweep, inner: inner, outer: outer), fill: Paint(.missing))]))
                if p.share > 0 {
                    b.add(.shapes([Layer.Shape(id: "row\(p.row.index)", steps: Geometry.wedge(from: 0, to: gaugeSweep * p.share, inner: inner, outer: outer), fill: Paint(.area))]))
                }
                let percent = "\(b.text((p.share * 1000).rounded() / 10)) %", middle = (inner + outer) / 2
                b.add(.labels([Layer.Label(text: "\(p.name) \(percent)", x: at(0), y: at(middle), role: .nodeLabel, anchor: .leading, distance: 5, fit: PlanPoint(1.9, many ? step * 1.15 : step), movable: false)]))
                let place = Geometry.polar(gaugeSweep * p.share / 2, middle)
                b.item(p.row, x: at(place.x), y: at(place.y), extra: "\(percent) of the range" + (p.beyond.map { ", " + $0 } ?? ""))
            }
            progressLimits(&b, all)
            return b.done()
        },
    ]
}
