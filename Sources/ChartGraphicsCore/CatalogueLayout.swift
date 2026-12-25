// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Positions for types whose rows say only what belongs together. The planners read and check these positions like supplied ones.
enum CatalogueLayout {
    // MARK: Hierarchies

    /// The parts of every part, by position of the row, and all positions from the top down.
    private static func order(_ rows: [Row]) throws -> (children: [[Int]], order: [Int]) {
        let index = Dictionary(uniqueKeysWithValues: try rows.enumerated().map { (try $1.text("node"), $0) })
        var children = [[Int]](repeating: [], count: rows.count), order: [Int] = [], next = 0
        for (i, row) in rows.enumerated() {
            if let parent = index[try row.text("parent")] { children[parent].append(i) } else { order.append(i) }
        }
        while next < order.count { order += children[order[next]]; next += 1 }
        return (children, order)
    }

    static func icicle(_ input: inout Input) throws {
        try CatalogueInput.hierarchy(&input)
        let (children, order) = try order(input.rows), weights = try input.rows.map { try $0.number("weight") }
        var spans = weights.map { _ in (0.0, 1.0) }
        for i in order {
            var from = spans[i].0
            for c in children[i] {
                spans[c] = (from, c == children[i].last ? spans[i].1 : from + (spans[i].1 - spans[i].0) * weights[c] / weights[i])
                from = spans[c].1
            }
            (input.rows[i].values["x0"], input.rows[i].values["x1"]) = (.number(spans[i].0), .number(spans[i].1))
        }
    }

    /// Rows of rectangles that are as square as possible in the shape of the drawing (Bruls, Huizing and van Wijk, 2000).
    static func treemap(_ input: inout Input) throws {
        try CatalogueInput.hierarchy(&input)
        let (children, order) = try order(input.rows), weights = try input.rows.map { try $0.number("weight") }
        let size = (try input.setting("width"), try input.setting("height"))
        struct Box { var x = 0.0, y = 0.0, w = 0.0, h = 0.0 }
        var boxes = weights.map { _ in Box(w: size.0, h: size.1) }
        for i in order {
            var free = boxes[i], open = children[i].sorted { (weights[$1], $0) < (weights[$0], $1) }[...]
            let scale = free.w * free.h / weights[i]
            func worst(_ areas: [Double], _ side: Double) -> Double {
                let sum = areas.reduce(0, +)
                return max(side * side * (areas.max() ?? 0) / (sum * sum), sum * sum / (side * side * (areas.min() ?? 1)))
            }
            while let first = open.first {
                let side = min(free.w, free.h)
                var line = [first], areas = [weights[first] * scale]
                for c in open.dropFirst() {
                    let more = areas + [weights[c] * scale]
                    guard worst(more, side) <= worst(areas, side) else { break }
                    line.append(c)
                    areas = more
                }
                open = open.dropFirst(line.count)
                let sum = areas.reduce(0, +), wide = free.w >= free.h
                // The last line takes what is left, so that rounding leaves no gap.
                let depth = open.isEmpty ? max(free.w, free.h) : sum / side
                var along = 0.0
                for (c, area) in zip(line, areas) {
                    let length = side * area / sum
                    boxes[c] = wide ? Box(x: free.x, y: free.y + along, w: depth, h: length) : Box(x: free.x + along, y: free.y, w: length, h: depth)
                    along += length
                }
                if wide { free.x += depth; free.w -= depth } else { free.y += depth; free.h -= depth }
            }
            let box = boxes[i]
            for (name, value) in [("x0", box.x / size.0), ("x1", (box.x + box.w) / size.0), ("y0", box.y / size.1), ("y1", (box.y + box.h) / size.1)] {
                input.rows[i].values[name] = .number(value)
            }
        }
    }

    struct Circle { var x = 0.0, y = 0.0, r = 0.0 }

    /// Circles in circles. A group has room for its name above its parts.
    static func circles(_ input: inout Input) throws {
        try CatalogueInput.hierarchy(&input)
        guard input.rows.count <= 500 else { throw ChartIssue(.limit, "\(input.rows.count) circles; at most 500 are packed", path: "/data") }
        let (children, order) = try order(input.rows)
        var circles = try input.rows.map { Circle(r: (try $0.number("weight")).squareRoot()) }
        for i in order.reversed() where !children[i].isEmpty {
            let sorted = children[i].sorted { (circles[$1].r, $0) < (circles[$0].r, $1) }
            let air = circles[sorted[0]].r * 0.04
            let (placed, radius) = cluster(sorted.map { circles[$0].r + air })
            for (c, circle) in zip(sorted, placed) { (circles[c].x, circles[c].y) = (circle.x, circle.y) }
            // A root that only names the unit has no name to show.
            circles[i].r = radius * (i < input.supplied.count ? 1.2 : 1.02)
        }
        let scale = 160 / circles[order[0]].r
        (circles[order[0]].x, circles[order[0]].y) = (160 / scale, 160 / scale)
        for i in order {
            let own = circles[i]
            // The names of the groups stand at the top, so their parts move down a little.
            for c in children[i] { circles[c].x += own.x; circles[c].y += own.y + (i < input.supplied.count ? own.r * 0.14 : 0) }
            (input.rows[i].values["x"], input.rows[i].values["y"], input.rows[i].values["r"]) = (.number(own.x * scale), .number(own.y * scale), .number(own.r * scale))
        }
        input.context["coordinateSpace"] = "320 by 320"
    }

    /// Circles side by side, each as near to the middle as it fits, and the radius of a circle around all of them, whose middle is 0, 0.
    static func cluster(_ radii: [Double]) -> (circles: [Circle], radius: Double) {
        var placed: [Circle] = []
        for radius in radii {
            if placed.count < 2 { placed.append(Circle(x: placed.first.map { $0.r + radius } ?? 0, r: radius)); continue }
            let weight = placed.reduce(0) { $0 + $1.r * $1.r }
            let middle = (x: placed.reduce(0) { $0 + $1.x * $1.r * $1.r } / weight, y: placed.reduce(0) { $0 + $1.y * $1.r * $1.r } / weight)
            var spots: [(circle: Circle, distance: Double)] = []
            for (i, first) in placed.enumerated() {
                for second in placed[..<i] {
                    let dx = second.x - first.x, dy = second.y - first.y, distance = hypot(dx, dy), a = first.r + radius, b = second.r + radius
                    guard distance > 0, distance <= a + b else { continue }
                    let along = (a * a - b * b + distance * distance) / (2 * distance), across = max(a * a - along * along, 0).squareRoot()
                    for side in [-1.0, 1] {
                        let spot = Circle(x: first.x + (along * dx - side * across * dy) / distance, y: first.y + (along * dy + side * across * dx) / distance, r: radius)
                        spots.append((spot, hypot(spot.x - middle.x, spot.y - middle.y)))
                    }
                }
            }
            let free = spots.sorted { $0.distance < $1.distance }.first { spot, _ in
                placed.allSatisfy { hypot($0.x - spot.x, $0.y - spot.y) >= ($0.r + radius) * (1 - 1e-9) }
            }
            // Beside everything, should no two circles leave a place between them.
            placed.append(free?.circle ?? Circle(x: (placed.map { $0.x + $0.r }.max() ?? 0) + radius, r: radius))
        }
        guard placed.count > 1 else { return (placed, placed.first?.r ?? 0) }
        // The middle moves towards the farthest circle, in smaller and smaller steps.
        var middle = (x: 0.0, y: 0.0)
        func reach(_ circle: Circle) -> Double { hypot(circle.x - middle.x, circle.y - middle.y) + circle.r }
        for step in 1...400 {
            guard let far = placed.max(by: { reach($0) < reach($1) }), reach(far) > far.r else { break }
            let share = reach(far) / Double(step + 1) / (reach(far) - far.r)
            (middle.x, middle.y) = (middle.x + (far.x - middle.x) * share, middle.y + (far.y - middle.y) * share)
        }
        return (placed.map { Circle(x: $0.x - middle.x, y: $0.y - middle.y, r: $0.r) }, placed.map(reach).max() ?? 0)
    }

    /// The leaves stand below each other in the order of the rows, a group in the middle of its parts. The planner reads the links.
    static func dendrogram(_ input: inout Input) throws {
        try input.unique("node")
        let names = try input.rows.map { try $0.text("node") }, index = Dictionary(uniqueKeysWithValues: zip(names, names.indices))
        var parents = [Int?](), children = [[Int]](repeating: [], count: names.count)
        for (i, row) in input.rows.enumerated() {
            guard let name = row.values["parent"]?.stringValue else { parents.append(nil); continue }
            guard let parent = index[name] else { throw row.issue(.reference, "the parent '\(name)' does not exist", "parent") }
            parents.append(parent)
            children[parent].append(i)
        }
        let roots = parents.indices.filter { parents[$0] == nil }
        guard roots.count < 2 else { throw input.rows[roots[1]].issue(.reference, "exactly one row has no parent", "parent") }
        guard let root = roots.first else { throw ChartIssue(.reference, "exactly one row has no parent", path: "/data") }
        guard names.count > 1 else { throw ChartIssue(.incomplete, "a tree needs at least two nodes", path: "/data") }
        // Depth first, so that the leaves of a group stay together.
        var order: [Int] = [], open = [root]
        while let i = open.popLast() { order.append(i); open += children[i].reversed() }
        if let lost = Set(names.indices).subtracting(order).min() { throw input.rows[lost].issue(.reference, "the node is below itself", "parent") }
        var height = [Double](repeating: 0, count: names.count), y = height, line = 0.0
        for i in order where children[i].isEmpty { y[i] = -line; line += 1 }
        for i in order.reversed() {
            guard let first = children[i].first, let last = children[i].last else { continue }
            height[i] = (children[i].map { height[$0] }.max() ?? 0) + 1
            y[i] = (y[first] + y[last]) / 2
        }
        let labels = Dictionary(uniqueKeysWithValues: zip(names, input.rows).map { ($0, $1.values["label"] ?? .string($0)) })
        input.context["labels"] = .object(labels)
        input.rows = order.dropFirst().compactMap { i in
            guard let p = parents[i] else { return nil }
            var row = input.rows[i]
            row.values.merge(["child": .string(names[i]), "x1": .number(-height[p]), "y1": .number(y[p]), "x2": .number(-height[i]), "y2": .number(y[i])]) { $1 }
            return row
        }
    }

    // MARK: Networks

    /// Columns from left to right: a thing stands behind all that lead to it. Arrows that close a circle do not count.
    static func columns(_ input: inout Input) throws {
        var index: [String: Int] = [:], links: [(from: Int, to: Int)] = []
        for row in input.rows {
            let ends = try ["source", "target"].map { field -> Int in
                let name = try row.text(field), i = index[name] ?? index.count
                index[name] = i
                return i
            }
            guard ends[0] != ends[1] else { throw row.issue(.unsupported, "a self loop needs its own geometry", "target") }
            links.append((ends[0], ends[1]))
        }
        guard index.count <= 500 else { throw ChartIssue(.limit, "\(index.count) things; at most 500 are laid out", path: "/data") }
        var next = [[Int]](repeating: [], count: index.count)
        for link in links { next[link.from].append(link.to) }
        // Depth first in the order of the rows. A link to a thing that is still open closes a circle.
        var state = next.map { _ in 0 }, finished: [Int] = [], back = Set<[Int]>()
        for start in next.indices where state[start] == 0 {
            var path = [(node: start, step: 0)]
            state[start] = 1
            while let top = path.last {
                guard top.step < next[top.node].count else { state[top.node] = 2; finished.append(top.node); path.removeLast(); continue }
                path[path.count - 1].step += 1
                let to = next[top.node][top.step]
                if state[to] == 1 { back.insert([top.node, to]) } else if state[to] == 0 { state[to] = 1; path.append((to, 0)) }
            }
        }
        var column = next.map { _ in 0 }
        for i in finished.reversed() { for to in next[i] where !back.contains([i, to]) { column[to] = max(column[to], column[i] + 1) } }
        var stacks = [[Int]](repeating: [], count: (column.max() ?? 0) + 1)
        for i in next.indices { stacks[column[i]].append(i) }
        // Things move towards the middle of what they are linked with, which removes most crossings.
        var near = next
        for link in links { near[link.to].append(link.from) }
        var y = next.map { _ in 0.0 }
        func place(_ c: Int, shift: Double = 0) { for (n, i) in stacks[c].enumerated() { y[i] = Double(stacks[c].count - 1) / 2 - Double(n) + shift } }
        stacks.indices.forEach { place($0) }
        for pass in 0..<8 {
            for c in pass % 2 == 0 ? Array(stacks.indices) : stacks.indices.reversed() {
                let wish = Dictionary(uniqueKeysWithValues: stacks[c].map { i in (i, near[i].isEmpty ? y[i] : near[i].reduce(0) { $0 + y[$1] } / Double(near[i].count)) })
                stacks[c] = stacks[c].enumerated().sorted { a, b in (-(wish[a.element] ?? 0), a.offset) < (-(wish[b.element] ?? 0), b.offset) }.map(\.element)
                place(c)
            }
        }
        // A column moves up or down while a link of others runs through one of its things.
        if links.count <= 2000 {
            func covered(_ c: Int) -> Int {
                links.reduce(0) { sum, link in
                    let (a, b) = (link.from, link.to), low = min(column[a], column[b]), high = max(column[a], column[b])
                    guard low < c, c < high else { return sum }
                    let height = y[a] + (y[b] - y[a]) * Double(c - column[a]) / Double(column[b] - column[a])
                    return sum + stacks[c].count { abs(y[$0] - height) < 0.2 }
                }
            }
            for _ in 0..<2 {
                for c in stacks.indices.dropFirst().dropLast() where covered(c) > 0 {
                    var best = (count: Int.max, shift: 0.0)
                    for shift in [0, 0.35, -0.35, 0.5, -0.5, 0.75, -0.75, 1, -1] {
                        place(c, shift: shift)
                        if covered(c) < best.count { best = (covered(c), shift) }
                    }
                    place(c, shift: best.shift)
                }
            }
        }
        for (r, link) in links.enumerated() {
            for (name, value) in [("x1", Double(column[link.from]) * 1.5), ("y1", y[link.from]), ("x2", Double(column[link.to]) * 1.5), ("y2", y[link.to])] {
                input.rows[r].values[name] = .number(value)
            }
        }
    }

    // MARK: Seats

    /// Rows of a semicircle with equal distances. The seats are filled from left to right.
    static func seats(_ input: inout Input) throws {
        try input.unique("group")
        let names = try input.rows.map { try $0.text("group") }, counts = try input.rows.map { try $0.integer("seats") }, all = counts.reduce(0, +)
        guard (1...2000).contains(all) else { throw ChartIssue(all == 0 ? .sum : .limit, "all groups together have 1 to 2000 seats, not \(all)", path: "/data") }
        let inner = 0.4
        func radii(_ rows: Int) -> [Double] { rows == 1 ? [1] : (0..<rows).map { inner + (1 - inner) * Double($0) / Double(rows - 1) } }
        // As many rows as it takes to have the seats of a row about as far apart as the rows.
        var rows = 1
        while rows < all, radii(rows).reduce(0, { $0 + .pi * $1 / (rows == 1 ? 0.3 : (1 - inner) / Double(rows - 1)) + 1 }) < Double(all) { rows += 1 }
        let ring = radii(rows), shares = CatalogueInput.largestRemainder(ring, of: all)
        let places = zip(ring, shares).flatMap { radius, count in
            (0..<count).map { (angle: count == 1 ? 0.5 : Double($0) / Double(count - 1), radius: radius) }
        }.sorted { ($0.angle, -$0.radius) < ($1.angle, -$1.radius) }
        let empty = names.indices.filter { counts[$0] == 0 }.map { names[$0] }
        if !empty.isEmpty { input.notices.append(ChartDiagnostic(kind: .invisible, message: "no seats: \(empty.joined(separator: ", "))")) }
        input.rows = zip(zip(names, counts).flatMap { Array(repeating: $0, count: $1) }, places).enumerated().map { i, seat in
            let angle = .pi * (1 - seat.1.angle)
            return Row(index: i, values: ["group": .string(seat.0), "seat": .string("\(i + 1)"),
                                          "x": .number(seat.1.radius * cos(angle)), "y": .number(max(0, seat.1.radius * sin(angle)))])
        }
    }
}
