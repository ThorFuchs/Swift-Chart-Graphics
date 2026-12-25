// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Graphs, hierarchies and fields. The positions come from the input or, in the format of the catalogue, from `CatalogueLayout`.
extension Planner {
    static let cg12: [String: Recipe] = [
        "trees/hierarchy-layout/weighted-packed-containment": { input in
            let nodes = try tree(input)
            // For example "320 by 320 inner pixels".
            let numbers = try input.text("coordinateSpace").split(whereSeparator: { !$0.isNumber && $0 != "." }).compactMap { Double($0) }
            guard numbers.count >= 2, numbers[0] > 0, numbers[1] > 0 else { throw input.declaration("coordinateSpace", "expected a size such as '320 by 320'") }
            let circles = try nodes.map { (x: try $0.row.number("x"), y: try $0.row.number("y"), r: try $0.row.number("r")) }
            let slack = numbers[0] * 1e-6
            let leaves = nodes.indices.filter { nodes[$0].children.isEmpty }
            let unit = circles[leaves[0]].r * circles[leaves[0]].r / nodes[leaves[0]].weight
            for (i, node) in nodes.enumerated() {
                let c = circles[i]
                guard c.x - c.r >= -slack, c.y - c.r >= -slack, c.x + c.r <= numbers[0] + slack, c.y + c.r <= numbers[1] + slack else { throw node.row.issue(.geometry, "the circle leaves the coordinate space", "r") }
                if node.children.isEmpty, abs(c.r * c.r / node.weight / unit - 1) > 1e-2 { throw node.row.issue(.geometry, "the area of a leaf is not proportional to its weight", "r") }
                if let p = node.parent {
                    let q = circles[p]
                    guard hypot(c.x - q.x, c.y - q.y) + c.r <= q.r + slack else { throw node.row.issue(.geometry, "the circle reaches outside its parent", "r") }
                }
                for (n, a) in node.children.enumerated() {
                    for d in node.children.dropFirst(n + 1) where hypot(circles[a].x - circles[d].x, circles[a].y - circles[d].y) < circles[a].r + circles[d].r - slack {
                        throw nodes[d].row.issue(.geometry, "the circle overlaps '\(nodes[a].name)'")
                    }
                }
            }
            var b = Builder(input, .preparedGeometry)
            b.note("Layout: \(try input.text("layout")); leaf area shows \(try input.text("weightUnit")); the area of a parent has no meaning")
            // Prepared pixel rows run downward.
            b.panel(x: b.frame(0, numbers[0]), y: b.frame(-numbers[1], 0), equalUnits: true)
            let ordered = nodes.indices.sorted { (nodes[$0].depth, $0) < (nodes[$1].depth, $1) }
            b.add(.shapes(ordered.map { i in
                Layer.Shape(id: "row\(i)", steps: Geometry.circle(PlanPoint(circles[i].x, -circles[i].y), circles[i].r), fill: nodes[i].children.isEmpty ? Paint(.area) : Paint(.missing, opacity: 0.6), line: Paint(.muted), stroke: .hairline)
            }))
            let amounts = input.parameters["showValues"]?.boolValue ?? true
            b.add(.labels(leaves.map { i in
                Layer.Label(text: nodes[i].name + (amounts ? " \(b.text(nodes[i].weight))" : ""), x: at(circles[i].x), y: at(-circles[i].y), role: .nodeLabel, paint: Paint(.contrast(on: .area)), fit: PlanPoint(circles[i].r * 1.8, circles[i].r))
            }))
            // The layout keeps room for the name of a group at the top of its circle.
            if input.isCurrent {
                b.add(.labels(nodes.indices.filter { !nodes[$0].children.isEmpty && nodes[$0].row.index < input.supplied.count }.map { i in
                    Layer.Label(text: nodes[i].name, x: at(circles[i].x), y: at(circles[i].r * 0.86 - circles[i].y), role: .nodeLabel, paint: Paint(.contrast(on: .missing)), fit: PlanPoint(circles[i].r, circles[i].r * 0.24))
                }))
            }
            treeItems(&b, nodes) { PlanPoint(circles[$0].x, -circles[$0].y) }
            return b.done()
        },
        "trees/tree/cluster-dendrogram": { input in
            try input.unique("child")
            var place: [String: PlanPoint] = [:]
            var parent: [String: String] = [:]
            func fix(_ row: Row, _ name: String, _ p: PlanPoint, _ field: String) throws {
                if let known = place[name], known != p { throw row.issue(.reference, "'\(name)' has two positions", field) }
                place[name] = p
            }
            for row in input.rows {
                let a = try row.text("parent"), c = try row.text("child")
                guard a != c else { throw row.issue(.reference, "a node cannot be its own parent", "child") }
                parent[c] = a
                try fix(row, a, PlanPoint(try row.number("x1"), try row.number("y1")), "x1")
                try fix(row, c, PlanPoint(try row.number("x2"), try row.number("y2")), "x2")
            }
            let parents = Set(parent.values), roots = parents.filter { parent[$0] == nil }
            guard roots.count == 1 else { throw ChartIssue(.reference, roots.isEmpty ? "the edges form a cycle" : "exactly one root is required, found \(roots.count)", path: "/data") }
            for start in parent.keys.sorted() {
                var node = start, hops = 0
                while let next = parent[node] {
                    node = next
                    hops += 1
                    guard hops <= parent.count else { throw ChartIssue(.reference, "the edges form a cycle", path: "/data", identity: start) }
                }
            }
            let leaves = place.keys.filter { !parents.contains($0) }.sorted()
            let edge = place[leaves[0]]?.x ?? 0
            if let odd = try input.rows.first(where: { row in try !parents.contains(row.text("child")) && !near(row.number("x2"), edge, scale: edge) }) { throw odd.issue(.geometry, "all leaves need the same x", "x2") }
            var b = Builder(input, .preparedGeometry)
            b.note("Layout: \(try input.text("layout")); branch length: \(try input.text("branchMeaning"))")
            let xs = place.values.map(\.x), ys = place.values.map(\.y)
            let (x0, x1, y0, y1) = (xs.min() ?? 0, xs.max() ?? 1, ys.min() ?? 0, ys.max() ?? 1)
            let px = max(x1 - x0, 1e-9), py = max(y1 - y0, 1e-9)
            b.panel(x: b.frame(x0 - px * 0.15, x1 + px * 0.25), y: b.frame(y0 - py * 0.12, y1 + py * 0.12))
            b.add(.shapes(try input.rows.map { row in
                let a = PlanPoint(try row.number("x1"), try row.number("y1")), c = PlanPoint(try row.number("x2"), try row.number("y2"))
                return Layer.Shape(id: "row\(row.index)", steps: Geometry.polyline([a, PlanPoint(a.x, c.y), c]), line: Paint(.area))
            }))
            let names = place.keys.sorted(), labels = input.context["labels"]?.objectValue ?? [:]
            func shown(_ name: String) -> String { labels[name]?.stringValue ?? name }
            if input.flag("showEndpointDots") { b.add(.points(names.compactMap { n in place[n].map { Layer.Point(id: "node:\(n)", x: at($0.x), y: at($0.y), radius: 3, paint: Paint(.area)) } })) }
            b.add(.labels(names.compactMap { n in
                place[n].map { Layer.Label(text: shown(n), x: at($0.x), y: at($0.y), role: .nodeLabel, anchor: roots.contains(n) ? .leading : .trailing, distance: 6, backed: parents.contains(n)) }
            }))
            for name in names {
                guard let p = place[name] else { continue }
                let children = try input.rows.filter { try $0.text("parent") == name }.count
                b.item(shown(name), (parent[name].map { "child of \(shown($0))" } ?? "root") + (children > 0 ? ", \(children) children" : ", leaf"), x: at(p.x), y: at(p.y))
            }
            return b.done()
        },
        "graphs/network/arc-network": { input in
            var ordinal: [String: Int] = [:]
            var owner: [Int: String] = [:]
            // Also the things without a link have their place.
            for (i, name) in (input.isCurrent ? try input.list("nodeOrder") : []).enumerated() { (ordinal[name], owner[i]) = (i, name) }
            for row in input.rows {
                for (name, field) in [("source", "a"), ("target", "b")] {
                    let node = try row.text(name), i = try row.integer(field)
                    if let known = ordinal[node], known != i { throw row.issue(.reference, "'\(node)' has two positions", field) }
                    if let other = owner[i], other != node { throw row.issue(.reference, "position \(i) belongs to '\(other)'", field) }
                    ordinal[node] = i
                    owner[i] = node
                }
                guard try row.integer("a") != row.integer("b") else { throw row.issue(.unsupported, "a self loop has no arc", "b") }
            }
            let opacity = try input.setting("strokeOpacity")
            var b = Builder(input, .preparedGeometry)
            b.note("Layout: \(try input.text("layout")); arcs have no direction")
            let positions = owner.keys.sorted(), low = Double(positions[0]), high = Double(positions[positions.count - 1])
            let tallest = try input.rows.map { abs(try $0.number("a") - $0.number("b")) / 2 }.max() ?? 1
            b.panel(x: b.frame(low - 0.5, high + 0.5), y: b.frame(-max(0.35, tallest * 0.25), tallest * 1.08), equalUnits: true)
            repeated(&b, try input.rows.map { [try $0.text("source"), try $0.text("target")].sorted() })
            b.add(.shapes(try input.rows.map { row in
                let a = min(try row.number("a"), try row.number("b")), c = max(try row.number("a"), try row.number("b")), r = (c - a) / 2
                return Layer.Shape(id: "row\(row.index)", steps: [.move(PlanPoint(a, 0))] + Geometry.arc(PlanPoint(a + r, 0), radius: r, from: -90, to: 90), line: Paint(.area, opacity: opacity))
            }))
            b.add(.points(positions.map { Layer.Point(id: "node\($0)", x: at(Double($0)), y: at(0), radius: 4.5, paint: Paint(.label)) }))
            b.add(.labels(positions.compactMap { i in owner[i].map { Layer.Label(text: $0, x: at(Double(i)), y: at(0), role: .nodeLabel, anchor: .below, distance: 7) } }))
            for row in input.rows {
                let a = try row.number("a"), c = try row.number("b")
                b.item("\(try row.text("source")) and \(try row.text("target"))", "edge from position \(b.text(a)) to \(b.text(c))", x: at((a + c) / 2), y: at(abs(a - c) / 2))
            }
            return b.done()
        },
        "graphs/network/positioned-network": { input in
            var place: [String: PlanPoint] = [:], order: [String] = []
            for (i, node) in (input.context["nodes"]?.arrayValue ?? []).enumerated() {
                guard let id = node["id"]?.stringValue, let x = node["x"]?.numberValue, let y = node["y"]?.numberValue else { throw ChartIssue(.schema, "a node needs id, x and y", path: "/context/nodes/\(i)") }
                guard place.updateValue(PlanPoint(x, y), forKey: id) == nil else { throw ChartIssue(.duplicate, "the node occurs twice", path: "/context/nodes/\(i)/id", identity: id) }
                order.append(id)
            }
            guard Set(place.values).count == place.count else { throw ChartIssue(.geometry, "two nodes share a position", path: "/context/nodes") }
            var edges: [(Row, PlanPoint, PlanPoint)] = []
            for row in input.rows {
                let s = try row.text("source"), t = try row.text("target")
                guard let a = place[s] else { throw row.issue(.reference, "the node '\(s)' does not exist", "source") }
                guard let c = place[t] else { throw row.issue(.reference, "the node '\(t)' does not exist", "target") }
                guard s != t else { throw row.issue(.unsupported, "a self loop needs its own geometry", "target") }
                edges.append((row, a, c))
            }
            var b = Builder(input, .preparedGeometry)
            b.note("Positions are supplied; distance has no measured meaning")
            networkPanel(&b, Array(place.values))
            repeated(&b, try input.rows.map { [try $0.text("source"), try $0.text("target")].sorted() })
            b.add(.shapes(edges.map { Layer.Shape(id: "row\($0.0.index)", steps: Geometry.polyline([$0.1, $0.2]), line: Paint(.muted)) }))
            nodes(&b, order, place, radius: 5.25)
            for (row, a, c) in edges { b.item("\(try row.text("source")) and \(try row.text("target"))", "link", x: at((a.x + c.x) / 2), y: at((a.y + c.y) / 2)) }
            return b.done()
        },
        "graphs/network/directed-network": { input in
            let radius = try input.points("nodeRadius")
            var place: [String: PlanPoint] = [:], order: [String] = []
            for row in input.rows {
                for (name, x, y) in [("source", "x1", "y1"), ("target", "x2", "y2")] {
                    let id = try row.text(name), p = PlanPoint(try row.number(x), try row.number(y))
                    if let known = place[id] { if known != p { throw row.issue(.reference, "'\(id)' has two positions", x) } } else { order.append(id) }
                    place[id] = p
                }
                guard try row.text("source") != row.text("target") else { throw row.issue(.unsupported, "a self loop needs its own geometry", "target") }
            }
            guard Set(place.values).count == place.count else { throw ChartIssue(.geometry, "two nodes share a position", path: "/data") }
            var b = Builder(input, .preparedGeometry)
            b.note("Layout: \(try input.text("layout")); arrows point from source to target")
            b.diagnose(.convention, "nodes without edges cannot be expressed in this input")
            networkPanel(&b, Array(place.values))
            let pairs = try input.rows.map { [try $0.text("source"), try $0.text("target")] }
            repeated(&b, pairs)
            let known = Set(pairs)
            if pairs.contains(where: { known.contains([$0[1], $0[0]]) }) { b.diagnose(.coincident, "opposite edges share one line with an arrow at each end") }
            b.add(.arrows(try input.rows.map { row in
                Layer.Arrow(id: "row\(row.index)", fromX: at(try row.number("x1")), fromY: at(try row.number("y1")), toX: at(try row.number("x2")), toY: at(try row.number("y2")), paint: Paint(.muted), head: 8, trim: radius + 1)
            }))
            nodes(&b, order, place, radius: radius)
            for row in input.rows { b.item("\(try row.text("source")) to \(try row.text("target"))", "directed edge", x: at((try row.number("x1") + row.number("x2")) / 2), y: at((try row.number("y1") + row.number("y2")) / 2)) }
            return b.done()
        },
        "fields/field-raster/sampled-field-raster": { input in
            try input.unique("x", "y")
            let log = input.choice("colorScale") == "log", smooth = input.choice("interpolation") == "barycentric"
            let values = try input.rows.map { try $0.number("value") }, data = try points(input.rows, "x", "y")
            if log, let i = values.firstIndex(where: { $0 <= 0 }) { throw input.rows[i].issue(.range, "a logarithmic scale needs positive values", "value") }
            var b = Builder(input, .grid)
            b.note("Sampling: \(try input.text("sampling")); interpolation: \(input.choice("interpolation")); \(log ? "logarithmic" : "linear") colour scale")
            let scale = try b.scale(.sequential, try input.text("valueUnit"), values, log: log)
            let grid = try raster(&b, input, data)
            if try input.text("sampling").lowercased() == "regular grid" {
                for (field, positions) in [("x", grid.xs), ("y", grid.ys)] {
                    if let after = Statements.unevenStep(positions) {
                        throw input.declaration("sampling", "the \(field) positions are not evenly spaced after \(input.format.exact(after)); that is a rectilinear grid")
                    }
                }
            }
            if smooth {
                guard grid.xs.count > 1, grid.ys.count > 1 else { throw ChartIssue(.unsupported, "barycentric interpolation needs at least two rows and columns", path: "/parameters/interpolation") }
                let table = Dictionary(uniqueKeysWithValues: zip(data, values))
                let quads = (grid.xs.count - 1) * (grid.ys.count - 1)
                let fine = max(1, min(12, Int((20_000 / Double(quads)).squareRoot())))
                b.note("Colours between samples are interpolated on \(fine) by \(fine) steps per cell; outside the samples nothing is drawn")
                var blocks: [Layer.Block] = []
                var holes = 0
                for i in 0..<(grid.xs.count - 1) {
                    for j in 0..<(grid.ys.count - 1) {
                        let (xa, xb, ya, yb) = (grid.xs[i], grid.xs[i + 1], grid.ys[j], grid.ys[j + 1])
                        guard let q00 = table[PlanPoint(xa, ya)], let q10 = table[PlanPoint(xb, ya)], let q01 = table[PlanPoint(xa, yb)], let q11 = table[PlanPoint(xb, yb)] else { holes += 1; continue }
                        for m in 0..<fine {
                            for n in 0..<fine {
                                let u = (Double(m) + 0.5) / Double(fine), v = (Double(n) + 0.5) / Double(fine)
                                // Two triangles that share the diagonal from lower left to upper right.
                                let value = u >= v ? q00 + u * (q10 - q00) + v * (q11 - q10) : q00 + v * (q01 - q00) + u * (q11 - q01)
                                blocks.append(Layer.Block(id: "cell\(i).\(j).\(m).\(n)", x1: xa + (xb - xa) * Double(m) / Double(fine), x2: xa + (xb - xa) * Double(m + 1) / Double(fine),
                                                          y1: ya + (yb - ya) * Double(n) / Double(fine), y2: ya + (yb - ya) * Double(n + 1) / Double(fine), paint: Paint(scale.role(value)), outlined: false))
                            }
                        }
                    }
                }
                if holes > 0 { b.diagnose(.missing, "\(holes) cell\(holes == 1 ? " lacks" : "s lack") a corner sample and stay\(holes == 1 ? "s" : "") empty") }
                b.panels[0].x = exact(b, try input.text("xUnit"), grid.xs[0], grid.xs[grid.xs.count - 1])
                b.panels[0].y = exact(b, try input.text("yUnit"), grid.ys[0], grid.ys[grid.ys.count - 1])
                b.add(.blocks(blocks))
            } else {
                b.add(.blocks(zip(grid.boxes, values).enumerated().map { Layer.Block(id: "row\($0)", x1: $1.0.0, x2: $1.0.1, y1: $1.0.2, y2: $1.0.3, paint: Paint(scale.role($1.1)), outlined: false) }))
            }
            for (row, p) in zip(input.rows, data) { b.item(row, x: at(p.x), y: at(p.y)) }
            return b.done()
        },
        "fields/tessellation/group-convex-hull": { input in
            let opacity = try input.setting("opacity"), groups = try input.groups("group"), data = try points(input.rows, "x", "y")
            guard try input.text("metric") == "planar" else { throw ChartIssue(.unsupported, "only the planar metric is supported", path: "/context/metric") }
            var b = Builder(input, .preparedGeometry)
            b.note("The hull encloses the samples; it is not a confidence region")
            let slots = b.series(groups.map(\.name), as: .symbol)
            b.panel(x: try b.values(try input.text("xUnit"), data.map(\.x)), y: try b.values(try input.text("yUnit"), data.map(\.y)), equalUnits: try input.text("xUnit") == input.text("yUnit"))
            coincident(&b, data)
            for (name, rows) in groups {
                let slot = slots[name] ?? 0, hull = Geometry.hull(rows.map { data[$0.index] })
                guard hull.count >= 3 else { throw rows[0].issue(.geometry, "'\(name)' needs three samples that are not on one line", "group") }
                b.add(.shapes([Layer.Shape(id: name, steps: Geometry.polyline(hull, closed: true), fill: Paint(.categorical(slot), opacity: opacity), line: Paint(.categorical(slot)), stroke: .categorical(slot))]))
                b.add(.points(rows.map { Layer.Point(id: "row\($0.index)", x: at(data[$0.index].x), y: at(data[$0.index].y), radius: 3.5, symbol: .categorical(slot), paint: Paint(.categorical(slot))) }))
                for row in rows { b.item(row, x: at(data[row.index].x), y: at(data[row.index].y), extra: hull.contains(data[row.index]) ? "on the hull" : "inside the hull") }
            }
            return b.done()
        },
        "fields/vector-field/vector-field": { input in
            try input.unique("x", "y")
            let scale = try input.setting("vectorScale"), data = try points(input.rows, "x", "y")
            let tips = try zip(input.rows, data).map { PlanPoint(try input.finite($1.x + scale * $0.number("u"), "an arrow"), try input.finite($1.y + scale * $0.number("v"), "an arrow")) }
            var b = Builder(input, .preparedGeometry)
            b.note("Arrow length is \(b.text(scale)) axis unit\(scale == 1 ? "" : "s") per \(try input.text("vectorUnit")), from the sample position")
            b.panel(x: try b.values(try input.text("xUnit"), (data + tips).map(\.x)), y: try b.values(try input.text("yUnit"), (data + tips).map(\.y)), equalUnits: true)
            b.add(.points(zip(data, tips).enumerated().map { Layer.Point(id: "site\($0)", x: at($1.0.x), y: at($1.0.y), radius: $1.0 == $1.1 ? 4 : 2, symbol: $1.0 == $1.1 ? .ring : .circle, paint: Paint(.area)) }))
            b.add(.arrows(zip(data, tips).enumerated().filter { $1.0 != $1.1 }.map { Layer.Arrow(id: "row\($0)", fromX: at($1.0.x), fromY: at($1.0.y), toX: at($1.1.x), toY: at($1.1.y), paint: Paint(.area), head: 7) }))
            let still = zip(data, tips).filter { $0 == $1 }.count
            if still > 0 { b.diagnose(.invisible, "\(still) zero vector\(still == 1 ? " is" : "s are") drawn as an open circle") }
            for (row, p) in zip(input.rows, data) {
                let u = try row.number("u"), v = try row.number("v")
                b.item(row, x: at(p.x), y: at(p.y), extra: "magnitude \(b.text(hypot(u, v)))")
            }
            return b.done()
        },
    ]

    static func networkPanel(_ b: inout Builder, _ places: [PlanPoint]) {
        let xs = places.map(\.x), ys = places.map(\.y)
        let (x0, x1, y0, y1) = (xs.min() ?? 0, xs.max() ?? 1, ys.min() ?? 0, ys.max() ?? 1)
        let pad = max(x1 - x0, y1 - y0, 1e-9) * 0.14
        b.panel(x: b.frame(x0 - pad, x1 + pad), y: b.frame(y0 - pad, y1 + pad), equalUnits: true)
    }

    static func nodes(_ b: inout Builder, _ order: [String], _ place: [String: PlanPoint], radius: Double) {
        b.add(.points(order.compactMap { id in place[id].map { Layer.Point(id: "node:\(id)", x: at($0.x), y: at($0.y), radius: radius, paint: Paint(.area)) } }))
        b.add(.labels(order.compactMap { id in place[id].map { Layer.Label(text: id, x: at($0.x), y: at($0.y), role: .nodeLabel, anchor: .above, distance: radius + 3) } }))
    }

    static func repeated(_ b: inout Builder, _ pairs: [[String]]) {
        let extra = pairs.count - Set(pairs).count
        if extra > 0 { b.diagnose(.coincident, "\(extra) repeated edge\(extra == 1 ? " lies" : "s lie") on another edge") }
    }
}
