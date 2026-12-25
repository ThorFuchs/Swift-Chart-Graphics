// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Prepared hierarchies, tiles, fields and network matrices.
extension Planner {
    struct Node { let row: Row; let name: String; let parent: Int?; let depth: Int; let weight: Double; var children: [Int] = [] }

    /// Checks identity, ancestry, depth and weight sums of a supplied hierarchy.
    static func tree(_ input: Input) throws -> [Node] {
        try input.unique("node")
        let sentinel = try input.text("rootSentinel")
        let index = Dictionary(uniqueKeysWithValues: try input.rows.map { (try $0.text("node"), $0.index) })
        var nodes = try input.rows.map { row -> Node in
            let name = try row.text("node"), parent = try row.text("parent")
            guard name != sentinel else { throw row.issue(.reference, "'\(sentinel)' is reserved for the root's parent", "node") }
            if parent != sentinel, index[parent] == nil { throw row.issue(.reference, "the parent '\(parent)' does not exist", "parent") }
            return Node(row: row, name: name, parent: parent == sentinel ? nil : index[parent], depth: try row.integer("depth"), weight: try row.number("weight"))
        }
        let roots = nodes.filter { $0.parent == nil }
        guard roots.count == 1, let root = roots.first else { throw ChartIssue(.reference, "exactly one root is required, found \(roots.count)", path: "/data") }
        guard root.depth == 0 else { throw root.row.issue(.reference, "the root has depth 0", "depth") }
        for (i, node) in nodes.enumerated() {
            guard let parent = node.parent else { continue }
            // Depth grows by one on every edge, which also rules out cycles.
            guard node.depth == nodes[parent].depth + 1 else { throw node.row.issue(.reference, "depth must be one more than the parent's depth", "depth") }
            nodes[parent].children.append(i)
        }
        for node in nodes where !node.children.isEmpty {
            let sum = node.children.reduce(0) { $0 + nodes[$1].weight }
            guard near(sum, node.weight, scale: node.weight) else { throw node.row.issue(.sum, "the children weigh \(input.format.string(sum)), the node \(input.format.string(node.weight))", "weight") }
        }
        return nodes
    }

    static func nodePaint(_ node: Node) -> Paint { Paint(node.children.isEmpty ? .area : .missing) }

    static let cg10: [String: Recipe] = [
        "trees/hierarchy-layout/icicle": { input in
            let nodes = try tree(input)
            let spans = try nodes.map { node -> (Double, Double) in
                let span = (try node.row.number("x0"), try node.row.number("x1"))
                guard span.0 < span.1 else { throw node.row.issue(.geometry, "x0 must be below x1", "x1") }
                return span
            }
            guard let root = nodes.firstIndex(where: { $0.parent == nil }) else { throw ChartIssue(.reference, "no root", path: "/data") }
            let unit = (spans[root].1 - spans[root].0) / nodes[root].weight
            for (i, node) in nodes.enumerated() {
                guard near(spans[i].1 - spans[i].0, node.weight * unit) else { throw node.row.issue(.geometry, "the width is not proportional to the weight", "x1") }
                if let p = node.parent, spans[i].0 < spans[p].0 - tolerance || spans[i].1 > spans[p].1 + tolerance { throw node.row.issue(.geometry, "the node reaches outside its parent", "x0") }
                let sorted = node.children.sorted { spans[$0].0 < spans[$1].0 }
                for (a, c) in zip(sorted, sorted.dropFirst()) where spans[c].0 < spans[a].1 - tolerance { throw nodes[c].row.issue(.geometry, "the node overlaps '\(nodes[a].name)'", "x0") }
            }
            let depth = nodes.map(\.depth).max() ?? 0
            var b = Builder(input, .preparedGeometry)
            b.note("Layout: \(try input.text("layout")); width shows \(try input.text("weightUnit")); depth is a level, not a measure")
            b.panel(x: b.frame(spans[root].0, spans[root].1), y: b.frame(0.0 - Double(depth) - 1, 0))
            b.add(.blocks(zip(nodes, spans).map { Layer.Block(id: "row\($0.row.index)", x1: $1.0, x2: $1.1, y1: 0.0 - Double($0.depth) - 1, y2: 0.0 - Double($0.depth), paint: nodePaint($0)) }))
            b.add(.labels(zip(nodes, spans).map {
                Layer.Label(text: "\($0.name) \(b.text($0.weight))", x: at(($1.0 + $1.1) / 2), y: at(-0.5 - Double($0.depth)), role: .nodeLabel, paint: Paint(.contrast(on: nodePaint($0).role)), fit: PlanPoint($1.1 - $1.0, 1))
            }))
            treeItems(&b, nodes) { i in PlanPoint((spans[i].0 + spans[i].1) / 2, -0.5 - Double(nodes[i].depth)) }
            return b.done()
        },
        "trees/hierarchy-layout/treemap": { input in
            let nodes = try tree(input)
            struct Box { let x0, x1, y0, y1: Double; var area: Double { (x1 - x0) * (y1 - y0) } }
            let boxes = try nodes.map { node -> Box in
                let box = Box(x0: try node.row.number("x0"), x1: try node.row.number("x1"), y0: try node.row.number("y0"), y1: try node.row.number("y1"))
                guard box.x0 < box.x1, box.y0 < box.y1 else { throw node.row.issue(.geometry, "a rectangle needs positive sides", box.x0 < box.x1 ? "y1" : "x1") }
                return box
            }
            let padding = try input.text("paddingPolicy").lowercased()
            let exactArea = padding.hasPrefix("none")
            let leaves = nodes.indices.filter { nodes[$0].children.isEmpty }
            let unit = boxes[leaves[0]].area / nodes[leaves[0]].weight
            for (i, node) in nodes.enumerated() {
                if exactArea, node.children.isEmpty, abs(boxes[i].area / node.weight / unit - 1) > 1e-4 { throw node.row.issue(.geometry, "the area is not proportional to the weight", "x1") }
                if let p = node.parent {
                    guard boxes[i].x0 >= boxes[p].x0 - tolerance, boxes[i].x1 <= boxes[p].x1 + tolerance, boxes[i].y0 >= boxes[p].y0 - tolerance, boxes[i].y1 <= boxes[p].y1 + tolerance else {
                        throw node.row.issue(.geometry, "the node reaches outside its parent", "x0")
                    }
                }
                let sorted = node.children.sorted { boxes[$0].x0 < boxes[$1].x0 }
                for (n, a) in sorted.enumerated() {
                    for c in sorted.dropFirst(n + 1) {
                        if boxes[c].x0 >= boxes[a].x1 - tolerance { break }
                        if boxes[c].y0 < boxes[a].y1 - tolerance, boxes[a].y0 < boxes[c].y1 - tolerance { throw nodes[c].row.issue(.geometry, "the node overlaps '\(nodes[a].name)'") }
                    }
                }
            }
            var b = Builder(input, .preparedGeometry)
            b.note("Layout: \(try input.text("layout")); padding: \(padding); leaf area shows \(try input.text("weightUnit"))")
            if !exactArea { b.diagnose(.comparability, "with padding, leaf areas are only approximately proportional to the weights") }
            // Prepared rows run downward.
            b.panel(x: b.frame(0, 1), y: b.frame(-1, 0))
            // The names of the groups have no room of their own, so colour tells them apart as far as the palette goes.
            var group = [Int?](repeating: nil, count: nodes.count)
            if input.isCurrent, let root = nodes.first(where: { $0.parent == nil }), (2...3).contains(root.children.count) {
                _ = b.series(root.children.map { nodes[$0].name }, as: .fill)
                func mark(_ i: Int, _ slot: Int) { group[i] = slot; nodes[i].children.forEach { mark($0, slot) } }
                for (slot, i) in root.children.enumerated() { mark(i, slot) }
            }
            func paint(_ i: Int) -> Paint { nodes[i].children.isEmpty ? Paint(group[i].map { .categorical($0) } ?? .area) : nodePaint(nodes[i]) }
            let ordered = nodes.indices.sorted { (nodes[$0].depth, $0) < (nodes[$1].depth, $1) }
            b.add(.blocks(ordered.map { Layer.Block(id: "row\($0)", x1: boxes[$0].x0, x2: boxes[$0].x1, y1: -boxes[$0].y1, y2: -boxes[$0].y0, paint: paint($0), key: group[$0].map(Builder.key)) }))
            b.add(.shapes(ordered.filter { nodes[$0].depth == 1 }.map { i in
                let q = boxes[i]
                return Layer.Shape(id: "branch\(i)", steps: Geometry.polyline([PlanPoint(q.x0, -q.y0), PlanPoint(q.x1, -q.y0), PlanPoint(q.x1, -q.y1), PlanPoint(q.x0, -q.y1)], closed: true), line: Paint(.background), stroke: Stroke(width: 3))
            }))
            b.add(.labels(leaves.map { i in
                Layer.Label(text: "\(nodes[i].name) \(b.text(nodes[i].weight))", x: at((boxes[i].x0 + boxes[i].x1) / 2), y: at(-(boxes[i].y0 + boxes[i].y1) / 2), role: .nodeLabel,
                            paint: Paint(.contrast(on: paint(i).role)), fit: PlanPoint(boxes[i].x1 - boxes[i].x0, boxes[i].y1 - boxes[i].y0))
            }))
            treeItems(&b, nodes) { i in PlanPoint((boxes[i].x0 + boxes[i].x1) / 2, -(boxes[i].y0 + boxes[i].y1) / 2) }
            return b.done()
        },
        "graphs/network/weighted-adjacency-matrix": { input in
            try input.unique("source", "target")
            let names = try input.declaredList("nodeOrder"), known = Set(names), policy = try input.text("selfEdgePolicy")
            for row in input.rows {
                for field in ["source", "target"] where !known.contains(try row.text(field)) { throw row.issue(.order, "'\(try row.text(field))' is not in nodeOrder", field) }
                if try row.text("source") == row.text("target"), try row.number("weight") > 0, policy != "allowed" { throw row.issue(.reference, "self edges are not allowed (\(policy))", "weight") }
            }
            try input.complete(names, "source", names, "target")
            let weights = try input.rows.map { try $0.number("weight") }
            var b = Builder(input, .grid)
            b.note("Rows are sources, columns are targets; a blank cell is an explicit zero, no edge")
            let scale = try b.scale(.sequential, try input.text("unit"), weights + [0])
            b.panel(x: b.categories("target", names), y: b.categories("source", names))
            b.add(.cells(try zip(input.rows, weights).map { row, w in Layer.Cell(id: "row\(row.index)", x: category(try row.text("target")), y: category(try row.text("source")), paint: Paint(w == 0 ? .background : scale.role(w))) }))
            if input.flag("showLabels") {
                b.add(.labels(try zip(input.rows, weights).filter { $1 > 0 }.map { row, w in Layer.Label(text: b.text(w), x: category(try row.text("target")), y: category(try row.text("source")), paint: Paint(.contrast(on: scale.role(w)))) }))
            }
            for (row, w) in zip(input.rows, weights) { b.item("\(try row.text("source")) to \(try row.text("target"))", w == 0 ? "no edge" : "weight \(b.text(w))", x: category(try row.text("target")), y: category(try row.text("source"))) }
            return b.done()
        },
        "fields/tile-map/tile-grid-map": { input in try tiles(input, note: "The supplied arrangement is schematic; tiles do not show geographic distance", labels: input.parameters["showLabels"]?.boolValue ?? true) },
        "fields/field-raster/categorical-field-raster": { input in
            try input.unique("x", "y")
            let classes = try input.names("class"), data = try points(input.rows, "x", "y")
            var b = Builder(input, .grid)
            b.note("Classification: \(try input.text("classification"))")
            let slots = b.series(classes, as: .fill)
            let cells = try raster(&b, input, data), kinds = try input.rows.map { slots[try $0.text("class")] ?? 0 }
            b.add(.blocks(try zip(input.rows, cells.boxes).map { row, q in
                let slot = slots[try row.text("class")] ?? 0
                return Layer.Block(id: "row\(row.index)", x1: q.0, x2: q.1, y1: q.2, y2: q.3, paint: Paint(.categorical(slot)), outlined: false, key: Builder.key(slot))
            }))
            if input.flag("showSamples") { b.add(.points(data.enumerated().map { Layer.Point(id: "sample\($0)", x: at($1.x), y: at($1.y), radius: 2.5, paint: Paint(.contrast(on: .categorical(kinds[$0])))) })) }
            for (row, p) in zip(input.rows, data) { b.item(row, x: at(p.x), y: at(p.y)) }
            return b.done()
        },
        "fields/planar-path/planar-route-paths": { input in try routes(input, stations: input.flag("showStops")) },
    ]

    static func treeItems(_ b: inout Builder, _ nodes: [Node], _ place: (Int) -> PlanPoint) {
        for (i, node) in nodes.enumerated() {
            let p = place(i)
            b.item(node.name, "weight \(b.text(node.weight)), level \(node.depth)" + (node.parent.map { ", in \(nodes[$0].name)" } ?? ", root") + (node.children.isEmpty ? "" : ", \(node.children.count) children"), x: at(p.x), y: at(p.y))
        }
    }

    static func tiles(_ input: Input, note: String, labels: Bool) throws -> ChartPlan {
        try input.unique("region")
        try input.unique("row", "column")
        // Without the list nobody can see that a region was left out.
        if let expected = input.context["regions"]?.arrayValue?.compactMap(\.stringValue) {
            let present = Set(try input.rows.map { try $0.text("region") }), missing = expected.filter { !present.contains($0) }
            guard missing.isEmpty else {
                throw ChartIssue(.incomplete, "no row for \(missing.count == 1 ? "region" : "regions") \(missing.map { "'\($0)'" }.joined(separator: ", "))", path: "/context/regions")
            }
            let known = Set(expected)
            for row in input.rows where !known.contains(try row.text("region")) {
                throw row.issue(.reference, "'\(try row.text("region"))' is not one of the declared regions", "region")
            }
        }
        var b = Builder(input, .grid)
        b.note(note)
        let scale = try b.scale(.sequential, try input.text("unit"), try input.rows.map { try $0.number("value") })
        try unitGrid(&b, rows: try input.rows.map { try $0.integer("row") }, columns: try input.rows.map { try $0.integer("column") })
        var texts: [Layer.Label] = []
        for row in input.rows {
            let x = try row.number("column"), y = 0.0 - (try row.number("row")), role = scale.role(try row.number("value"))
            b.add(.blocks([tile("row\(row.index)", x, y, Paint(role))]))
            texts.append(Layer.Label(text: try row.text("region"), x: at(x), y: at(y), role: .mapLabel, paint: Paint(.contrast(on: role)), fit: PlanPoint(0.92, 0.92)))
            b.item(row, x: at(x), y: at(y))
        }
        if labels { b.add(.labels(texts)) }
        return b.done()
    }

    /// Nearest-sample cells of a rectilinear grid. Samples off such a grid are rejected, not resampled.
    static func raster(_ b: inout Builder, _ input: Input, _ data: [PlanPoint]) throws -> (xs: [Double], ys: [Double], boxes: [(Double, Double, Double, Double)]) {
        let xs = Array(Set(data.map(\.x))).sorted(), ys = Array(Set(data.map(\.y))).sorted()
        let missing = xs.count * ys.count - data.count
        guard missing * 2 <= xs.count * ys.count else {
            throw ChartIssue(.unsupported, "the samples do not form a grid; scattered samples need a prepared raster", path: "/data")
        }
        if missing > 0 { b.diagnose(.missing, "\(missing) grid position\(missing == 1 ? " has" : "s have") no sample and stay\(missing == 1 ? "s" : "") empty") }
        func edges(_ values: [Double]) -> [Double] {
            guard values.count > 1 else { return [values[0] - 0.5, values[0] + 0.5] }
            let middle = zip(values, values.dropFirst()).map { $0 + ($1 - $0) / 2 }
            return [values[0] - (middle[0] - values[0])] + middle + [values[values.count - 1] + (values[values.count - 1] - middle[middle.count - 1])]
        }
        let ex = edges(xs), ey = edges(ys)
        let ix = Dictionary(uniqueKeysWithValues: xs.enumerated().map { ($1, $0) }), iy = Dictionary(uniqueKeysWithValues: ys.enumerated().map { ($1, $0) })
        b.panel(x: exact(b, try input.text("xUnit"), ex[0], ex[ex.count - 1]), y: exact(b, try input.text("yUnit"), ey[0], ey[ey.count - 1]), equalUnits: try input.text("xUnit") == input.text("yUnit"))
        return (xs, ys, data.map { p in
            let i = ix[p.x] ?? 0, j = iy[p.y] ?? 0
            return (ex[i], ex[i + 1], ey[j], ey[j + 1])
        })
    }

    static func routes(_ input: Input, stations: Bool) throws -> ChartPlan {
        let groups = try input.groups("route"), data = try points(input.rows, "x", "y")
        var b = Builder(input, .preparedGeometry)
        b.note("Frame: \(try input.text("frame")); equal units on both axes, no geographic meaning")
        let slots = b.series(groups.map(\.name), as: .line)
        let xs = data.map(\.x), ys = data.map(\.y)
        let pad = max((xs.max() ?? 0) - (xs.min() ?? 0), (ys.max() ?? 0) - (ys.min() ?? 0), 1e-9) * 0.06
        let x = exact(b, "x", (xs.min() ?? 0) - pad, (xs.max() ?? 1) + pad, grid: !stations), y = exact(b, "y", (ys.min() ?? 0) - pad, (ys.max() ?? 1) + pad, grid: !stations)
        b.panel(x: x, y: y, equalUnits: true)
        for (name, rows) in groups {
            try input.increasing(rows, "sequence")
            guard rows.count >= 2 else { throw rows[0].issue(.incomplete, "a route needs at least two positions", "route") }
            let slot = slots[name] ?? 0
            b.add(.shapes([Layer.Shape(id: name, steps: Geometry.polyline(rows.map { data[$0.index] }), line: Paint(.categorical(slot)), stroke: Stroke(width: 2.5, dash: Stroke.categorical(slot).dash))]))
            for row in rows { b.item(row, x: at(data[row.index].x), y: at(data[row.index].y)) }
        }
        if stations {
            // Stations of several routes at one position are a transfer.
            var visits: [PlanPoint: Set<String>] = [:]
            for row in input.rows { visits[data[row.index], default: []].insert(try row.text("route")) }
            let places = Array(Set(data)).sorted { ($0.x, $0.y) < ($1.x, $1.y) }
            b.add(.shapes(places.map { p in
                let transfer = (visits[p]?.count ?? 0) > 1
                return Layer.Shape(id: "station \(p.x) \(p.y)", steps: Geometry.circle(p, pad * (transfer ? 0.55 : 0.35)), fill: Paint(.background), line: Paint(.label))
            }))
            let transfers = visits.values.filter { $0.count > 1 }.count
            if transfers > 0 { b.note("\(transfers) transfer point\(transfers == 1 ? "" : "s"), drawn larger") }
        }
        return b.done()
    }
}
