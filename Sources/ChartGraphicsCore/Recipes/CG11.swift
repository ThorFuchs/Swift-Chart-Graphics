// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Polar views, comparisons and distributions with custom geometry.
extension Planner {
    /// Rings, spokes and labels of a compass or radar frame. The outer radius is 1 in panel units.
    /// The frame encloses what is drawn, so a triangle is not reduced to the size of its circle.
    static func polarFrame(_ b: inout Builder, rings: [(radius: Double, label: String)], spokes: [(bearing: Double, label: String)], straight: Bool = false) {
        let tips = straight ? spokes.map { Geometry.polar($0.bearing, 1) } : [PlanPoint(-1, -1), PlanPoint(1, 1)], margin = 0.28
        let xs = tips.map(\.x), ys = tips.map(\.y)
        b.panel(x: b.frame((xs.min() ?? -1) - margin, (xs.max() ?? 1) + margin), y: b.frame((ys.min() ?? -1) - margin, (ys.max() ?? 1) + margin), equalUnits: true)
        let center = PlanPoint(0, 0)
        b.add(.shapes(rings.filter { $0.radius > 0 }.map { ring in
            Layer.Shape(id: "ring", steps: straight ? Geometry.polyline(spokes.map { Geometry.polar($0.bearing, ring.radius) }, closed: true) : Geometry.circle(center, ring.radius), line: Paint(.stroke), stroke: .hairline)
        } + spokes.map { Layer.Shape(id: "spoke", steps: Geometry.polyline([center, Geometry.polar($0.bearing, 1)]), line: Paint(.stroke), stroke: .hairline) }))
        b.add(.labels(spokes.filter { !$0.label.isEmpty }.map { spoke in
            let p = Geometry.polar(spoke.bearing, 1), side = sin(spoke.bearing * .pi / 180)
            return Layer.Label(text: spoke.label, x: at(p.x), y: at(p.y), anchor: abs(side) < 0.3 ? (p.y > 0 ? .above : .below) : side > 0 ? .trailing : .leading, distance: 3)
        }))
    }

    static func scaleLabels(_ rings: [(radius: Double, label: String)], bearing: Double) -> Layer {
        .labels(rings.filter { $0.radius > 0 }.map { let p = Geometry.polar(bearing, $0.radius); return Layer.Label(text: $0.label, x: at(p.x), y: at(p.y), anchor: .center, backed: true) })
    }

    /// A bearing for ring labels: outside every drawn sector or on an edge between two, and as far from the named spokes as possible.
    static func freeBearing(_ bins: [Bin], named: [Double]) -> Double {
        func apart(_ a: Double, _ b: Double) -> Double { abs((a - b).remainder(dividingBy: 360)) }
        func rank(_ a: Double) -> (Int, Double) {
            let covered = bins.contains { $0.value > 0 && apart(a, ($0.start + $0.end) / 2) < ($0.end - $0.start) / 2 - 1e-6 }
            return (covered ? 0 : 1, min(45, named.map { apart(a, $0) }.min() ?? 45))
        }
        let candidates = stride(from: 22.5, to: 360, by: 22.5) + bins.map(\.end)
        return candidates.reduce(45) { rank($1) > rank($0) ? $1 : $0 }
    }

    static let compass: [(bearing: Double, label: String)] = [(0, "N"), (45, ""), (90, "E"), (135, ""), (180, "S"), (225, ""), (270, "W"), (315, "")]
}

extension Planner {
    /// Rings at round values up to the largest value. `area` places them at the square root.
    static func rings(_ b: Builder, _ largest: Double, area: Bool = false, unit: String) -> (limit: Double, rings: [(radius: Double, label: String)]) {
        let nice = Ticks.nice(0, largest, count: 3, format: b.input.format)
        return (nice.upper, nice.ticks.dropFirst().map { tick in
            let t = tick.value / nice.upper
            return (area ? t.squareRoot() : t, tick.label)
        })
    }

    struct Bin { let id: String; let start: Double; let end: Double; let value: Double; let label: String; let row: Row }

    static func rose(_ b: inout Builder, _ input: Input, _ bins: [Bin], area: Bool, unit: String, spokes: [(bearing: Double, label: String)]) {
        let scale = rings(b, bins.map(\.value).max() ?? 0, area: area, unit: unit)
        b.note(area ? "Area shows \(unit); rings mark equal values" : "Radius shows \(unit)")
        polarFrame(&b, rings: scale.rings, spokes: spokes)
        let radius = { (v: Double) in area ? (v / scale.limit).squareRoot() : v / scale.limit }
        b.add(.shapes(bins.filter { $0.value > 0 }.map { Layer.Shape(id: $0.id, steps: Geometry.wedge(from: $0.start, to: $0.end, outer: radius($0.value)), fill: Paint(.area, opacity: 0.75), line: Paint(.background)) }))
        b.add(scaleLabels(scale.rings, bearing: freeBearing(bins, named: spokes.filter { !$0.label.isEmpty }.map(\.bearing))))
        b.diagnose(.invisible, bins.filter { $0.value == 0 }.map(\.label), "zero has no sector")
        for bin in bins {
            let p = Geometry.polar((bin.start + bin.end) / 2, max(0.08, radius(bin.value) / 2))
            b.item(bin.label, "\(b.text(bin.value)) \(unit)", x: at(p.x), y: at(p.y))
        }
    }

    static let cg11: [String: Recipe] = [
        "keyed-measures/bar/pictorial-magnitude-bar": { input in
            try input.unique("category")
            let symbols: [String: PlanSymbol] = ["circle": .circle, "square": .square, "triangle": .triangle, "diamond": .diamond]
            guard let symbol = symbols[try input.text("symbol")] else { throw ChartIssue(.unsupported, "symbol '\(try input.text("symbol"))' is not available; use \(symbols.keys.sorted().joined(separator: ", "))", path: "/context/symbol") }
            let counts = try input.rows.map { row -> Int in
                let n = try row.integer("value")
                guard n >= 0 else { throw row.issue(.range, "a count is never negative", "value") }
                return n
            }
            guard counts.reduce(0, +) <= 2000 else { throw ChartIssue(.limit, "\(counts.reduce(0, +)) symbols exceed the limit of 2000", path: "/data") }
            let most = max(1, counts.max() ?? 1), names = try input.names("category")
            var b = Builder(input, .categorical)
            b.note("Each symbol is one of the \(try input.text("unit"))")
            b.panel(x: Axis(try input.text("unit"), .number(lower: 0, upper: Double(most)), ticks: Ticks.integers(0, most, format: input.format)), y: b.categories("", names))
            for (name, (row, count)) in zip(names, zip(input.rows, counts)) {
                b.add(.points((0..<count).map { Layer.Point(id: "row\(row.index)#\($0)", x: at(Double($0) + 0.5), y: category(name), radius: most <= 12 ? 9 : most <= 30 ? 5 : 2.5, symbol: symbol, paint: Paint(.area)) }))
                b.item(row, x: at(max(0.5, Double(count) - 0.5)), y: category(name))
            }
            b.diagnose(.invisible, zip(names, counts).filter { $1 == 0 }.map(\.0), "zero has no symbol")
            return b.done()
        },
        "keyed-measures/dot/category-change-arrow": { input in
            try input.unique("category")
            let earlier = try input.text("earlier"), later = try input.text("later")
            var b = Builder(input, .interval)
            b.note("Arrows run from \(earlier) to \(later)")
            b.panel(x: Builder.roomy(try b.values(try input.text("unit"), try input.rows.flatMap { [try $0.number("before"), try $0.number("after")] }), below: 0.03, above: 0.03), y: b.categories("", try input.names("category")))
            b.legend = [LegendEntry(label: earlier, paint: Paint(.muted), swatch: .symbol(.circle)), LegendEntry(label: "\(later), or no change", paint: Paint(.area), swatch: .symbol(.diamond))]
            for row in input.rows {
                let name = category(try row.text("category")), a = try row.number("before"), c = try row.number("after")
                if a == c {
                    b.add(.points([Layer.Point(id: "row\(row.index)", x: at(a), y: name, radius: 5, symbol: .diamond, paint: Paint(.area))]))
                } else {
                    b.add(.points([Layer.Point(id: "before\(row.index)", x: at(a), y: name, radius: 3.5, paint: Paint(.muted))]))
                    b.add(.arrows([Layer.Arrow(id: "row\(row.index)", fromX: at(a), fromY: name, toX: at(c), toY: name, paint: Paint(.area), head: 8)]))
                }
                b.add(.labels([Layer.Label(text: input.format.signed(c - a), x: at((a + c) / 2), y: name, anchor: .above, distance: 5)]))
                b.item(row, x: at(c), y: name, extra: a == c ? "no change" : "change \(input.format.signed(c - a))")
            }
            return b.done()
        },
        "keyed-measures/polar-area/directional-frequency-rose": { input in
            let encoding = try input.text("encoding"), unit = try input.text("unit")
            guard ["radius", "area"].contains(encoding) else { throw input.declaration("encoding", "encoding is radius or area") }
            let bins = try input.rows.map { row -> Bin in
                let a = try row.number("startDeg"), c = try row.number("endDeg"), w = try row.number("weight")
                guard a >= 0, c <= 360, a < c else { throw row.issue(.range, "a bin runs clockwise within 0 to 360 degrees", "endDeg") }
                guard w >= 0 else { throw row.issue(.range, "a weight is never negative", "weight") }
                return Bin(id: "row\(row.index)", start: a, end: c, value: w, label: "\(input.format.string(a))° to \(input.format.string(c))°", row: row)
            }
            for bin in bins where !near(bin.end - bin.start, bins[0].end - bins[0].start, scale: 360) { throw bin.row.issue(.range, "bins must have equal widths", "endDeg") }
            let sorted = bins.sorted { $0.start < $1.start }
            for (a, c) in zip(sorted, sorted.dropFirst()) where c.start < a.end - tolerance { throw c.row.issue(.geometry, "bins must not overlap", "startDeg") }
            guard bins.contains(where: { $0.value > 0 }) else { throw ChartIssue(.sum, "a rose needs a positive weight", path: "/data") }
            var b = Builder(input, .polar)
            let covered = bins.reduce(0) { $0 + $1.end - $1.start }
            if covered < 360 - tolerance { b.diagnose(.missing, "the bins cover \(b.text(covered)) of 360 degrees; the rest is not supplied") }
            rose(&b, input, bins, area: encoding == "area", unit: unit, spokes: compass)
            return b.done()
        },
        "keyed-measures/polar-area/radial-rose-area": { input in
            try input.unique("sector")
            try input.unique("category")
            let order = try input.declaredList("sectorOrder")
            try input.covers(order, "sectorOrder", field: "category")
            guard input.rows.count >= 3 else { throw ChartIssue(.incomplete, "a rose needs at least three categories", path: "/data") }
            let width = 360 / Double(input.rows.count)
            let bins = try input.rows.map { row -> Bin in
                let i = try row.integer("sector"), name = try row.text("category")
                guard i < order.count else { throw row.issue(.order, "sectors must be numbered from 0 without gaps", "sector") }
                guard order[i] == name else { throw row.issue(.order, "sectorOrder places '\(order[i])' at sector \(i)", "category") }
                return Bin(id: "row\(row.index)", start: (Double(i) - 0.5) * width, end: (Double(i) + 0.5) * width, value: try row.number("value"), label: name, row: row)
            }
            guard bins.contains(where: { $0.value > 0 }) else { throw ChartIssue(.sum, "a rose needs a positive value", path: "/data") }
            var b = Builder(input, .polar)
            rose(&b, input, bins, area: true, unit: try input.text("unit"), spokes: order.enumerated().map { (Double($0) * width, $1) })
            // The names stand at their sectors, so colour carries no identity and has no palette limit.
            if input.flag("showLegend") { b.legend = [LegendEntry(label: "Area in \(try input.text("unit"))", paint: Paint(.area, opacity: 0.75), swatch: .fill)] }
            return b.done()
        },
        "sample-populations/density/violin-density": { input in
            let groups = try input.groups("group")
            var b = Builder(input, .statistical)
            b.note("Mirrored prepared densities; normalization: \(try input.text("normalization")); one common width scale")
            if let bad = try input.rows.first(where: { try $0.number("density") < 0 }) { throw bad.issue(.range, "a density is never negative", "density") }
            let largest = try input.rows.map { try $0.number("density") }.max() ?? 0
            guard largest > 0 else { throw ChartIssue(.sum, "every density is zero", path: "/data") }
            b.panel(x: b.lanes("", groups.map(\.name), vertical: false), y: try b.values("value", try input.rows.map { try $0.number("x") }))
            for (lane, group) in groups.enumerated() {
                try input.increasing(group.rows, "x")
                try needsTwo(group.rows, "a density")
                let c = Double(lane), data = try points(group.rows, "x", "density")
                let right = data.map { PlanPoint(c + 0.42 * $0.y / largest, $0.x) }, left = data.reversed().map { PlanPoint(c - 0.42 * $0.y / largest, $0.x) }
                b.add(.shapes([Layer.Shape(id: group.name, steps: Geometry.polyline(right + left, closed: true), fill: Paint(.area, opacity: 0.4), line: Paint(.area))]))
                for (row, p) in zip(group.rows, data) { b.item(row, x: at(c), y: at(p.x)) }
            }
            return b.done()
        },
        "sample-populations/directional/directional-frequency-rose": { input in
            try input.unique("bearing")
            let width = try input.declaredNumber("sectorWidthDeg")
            guard width > 0, width <= 360, near(360 / width, (360 / width).rounded(), scale: 360) else { throw input.declaration("sectorWidthDeg", "sectors must divide a full circle") }
            guard try input.text("bearingConvention").lowercased().hasPrefix("north clockwise") else { throw ChartIssue(.unsupported, "bearings are degrees clockwise from north", path: "/context/bearingConvention") }
            let origin = try input.rows[0].number("bearing")
            let bins = try input.rows.map { row -> Bin in
                let a = try row.number("bearing"), step = (a - origin) / width
                guard near(step, step.rounded(), scale: 360) else { throw row.issue(.geometry, "the bearing is off the \(input.format.string(width)) degree grid", "bearing") }
                return Bin(id: "row\(row.index)", start: a - width / 2, end: a + width / 2, value: try row.number("count"), label: "\(input.format.string(a))°", row: row)
            }
            guard bins.contains(where: { $0.value > 0 }) else { throw ChartIssue(.sum, "the distribution has no positive count", path: "/data") }
            var b = Builder(input, .polar)
            b.note("Sectors of \(b.text(width)) degrees, centred on their bearing")
            let absent = Int((360 / width).rounded()) - bins.count
            if absent > 0 { b.diagnose(.missing, "\(absent) sector\(absent == 1 ? "" : "s") not supplied; that is not a zero count") }
            rose(&b, input, bins, area: true, unit: try input.text("weightUnit"), spokes: compass)
            return b.done()
        },
        "multivariate-observations/parallel-coordinates/parallel-coordinate-profile": { input in
            let (axes, groups) = try profiles(input, entity: "entity")
            var b = Builder(input, .series)
            b.note("Normalization: \(try input.text("normalization"))")
            let slots = b.series(groups.map(\.name), legend: input.flag("showLegend"), as: .line)
            b.panel(x: b.lanes("", axes, vertical: false, pad: 0.15), y: Axis("normalized value", .number(lower: 0, upper: 1), ticks: [0, 0.25, 0.5, 0.75, 1].map { Tick($0, b.text($0)) }))
            b.add(.rules(axes.indices.map { Layer.Rule(direction: .vertical, at: at(Double($0)), paint: Paint(.muted), stroke: .hairline) }))
            for (name, rows) in groups {
                addSeries(&b, name, try points(rows, "axis", "normalized"), slot: slots[name] ?? 0)
                for row in rows { b.item("\(name), \(axes[try row.integer("axis")])", b.text(try row.number("normalized")), x: at(try row.number("axis")), y: at(try row.number("normalized"))) }
            }
            return b.done()
        },
        "multivariate-observations/radar/radar-profile": { input in
            let (axes, groups) = try profiles(input, entity: "series")
            guard axes.count >= 3 else { throw input.declaration("axisOrder", "a radar needs at least three dimensions") }
            var b = Builder(input, .polar)
            b.note("Normalization: \(try input.text("normalization")); the enclosed area has no meaning")
            let slots = b.series(groups.map(\.name), as: .line)
            let turn = 360 / Double(axes.count), rings = [0.25, 0.5, 0.75, 1].map { (radius: $0, label: b.text($0)) }
            polarFrame(&b, rings: rings, spokes: axes.enumerated().map { (Double($0) * turn, $1) }, straight: true)
            for (name, rows) in groups {
                let slot = slots[name] ?? 0
                let data = try rows.map { Geometry.polar(Double(try $0.integer("axis")) * turn, try $0.number("value")) }
                b.add(.shapes([Layer.Shape(id: name, steps: Geometry.polyline(data, closed: true), fill: Paint(.categorical(slot), opacity: 0.12), line: Paint(.categorical(slot)), stroke: .categorical(slot))]))
                if input.flag("showMarkers") { b.add(.points(markers(data, id: name, radius: 3, symbol: .categorical(slot), role: .categorical(slot)))) }
                for (row, p) in zip(rows, data) { b.item("\(name), \(axes[try row.integer("axis")])", b.text(try row.number("value")), x: at(p.x), y: at(p.y)) }
            }
            // Beside the spoke with the smallest values, where the fewest lines cross. Between spokes the straight rings lie closer to the centre.
            let peaks = try axes.indices.map { axis in try groups.map { try $0.rows[axis].number("value") }.max() ?? 0 }
            let quiet = Double(peaks.indices.min { peaks[$0] < peaks[$1] } ?? 0) * turn
            b.add(.labels(rings.map { let p = Geometry.polar(quiet, $0.radius); return Layer.Label(text: $0.label, x: at(p.x), y: at(p.y), anchor: sin(quiet * .pi / 180) > 0.3 ? .above : .leading, distance: 3) }))
            return b.done()
        },
        "multivariate-observations/scatter/image-scatter": { input in
            guard try input.text("assetPolicy") == "host-local-only" else { throw ChartIssue(.unsupported, "assets come from the host only (host-local-only)", path: "/context/assetPolicy") }
            for row in input.rows {
                let name = try row.text("asset")
                guard name.count <= 128, name.unicodeScalars.allSatisfy({ $0.isASCII && ($0.properties.isAlphabetic || (48...57).contains($0.value) || "-_.".unicodeScalars.contains($0)) }), !name.hasPrefix(".") else {
                    throw row.issue(.reference, "an asset is a plain identifier, never a path or URL", "asset")
                }
            }
            let size = try input.points("imageSize"), data = try points(input.rows, "x", "y")
            var b = Builder(input, .series)
            // The image size is in points and the plot is not known here; half an image on 300 by 150 points fits.
            try scatterPanel(&b, input, grid: true, room: min(0.25, size / 200))
            b.add(.images(try zip(input.rows, data).map { Layer.Image(id: "row\($0.index)", asset: try $0.text("asset"), x: $1.x, y: $1.y, size: size) }))
            return b.done()
        },
        "multivariate-observations/scatter/polar-position-scatter": { input in
            let zeros: [String: Double] = ["north": 0, "east": 90, "south": 180, "west": 270]
            guard let zero = zeros[try input.text("zero")] else { throw input.declaration("zero", "zero is north, east, south or west") }
            let directions: [String: Double] = ["clockwise": 1, "counterclockwise": -1]
            guard let sign = directions[try input.text("direction")] else { throw input.declaration("direction", "direction is clockwise or counterclockwise") }
            for row in input.rows {
                let a = try row.number("angle")
                guard a >= 0, a < 360 else { throw row.issue(.range, "an angle lies in 0 up to 360 degrees", "angle") }
                guard try row.number("radius") >= 0 else { throw row.issue(.range, "a radius is never negative", "radius") }
            }
            var b = Builder(input, .polar)
            b.note("Angle 0 points \(try input.text("zero")), angles run \(try input.text("direction"))")
            let scale = rings(b, try input.rows.map { try $0.number("radius") }.max() ?? 0, unit: "")
            polarFrame(&b, rings: scale.rings, spokes: stride(from: 0.0, to: 360, by: 45).map { (zero + sign * $0, $0.truncatingRemainder(dividingBy: 90) == 0 ? "\(b.text($0))°" : "") })
            let data = try input.rows.map { Geometry.polar(zero + sign * (try $0.number("angle")), try $0.number("radius") / scale.limit) }
            coincident(&b, data)
            b.add(scaleLabels(scale.rings, bearing: zero + sign * 22.5))
            b.add(.points(markers(data, id: "row", radius: 4)))
            for (row, p) in zip(input.rows, data) { b.item(row, x: at(p.x), y: at(p.y)) }
            return b.done()
        },
        "multivariate-observations/ternary/ternary-composition": { input in
            try input.unique("id")
            let h = 3.0.squareRoot() / 2
            // Part A at the top, B at the lower left, C at the lower right.
            func place(_ a: Double, _ b: Double, _ c: Double) -> PlanPoint { PlanPoint(c + a / 2, a * h) }
            for row in input.rows {
                let sum = try row.number("a") + row.number("b") + row.number("c")
                guard near(sum, 1) else { throw row.issue(.sum, "the parts sum to \(input.format.string(sum)), not 1") }
            }
            var b = Builder(input, .preparedGeometry)
            let parts = [try input.text("partA"), try input.text("partB"), try input.text("partC")]
            guard Set(parts).count == 3 else { throw input.declaration("partC", "the three parts need different names") }
            b.note("Denominator: \(try input.text("denominator")); each grid line is 20 % of one part")
            b.panel(x: b.frame(-0.12, 1.12), y: b.frame(-0.1, h + 0.1), equalUnits: true)
            b.add(.shapes([1, 2, 3, 4].flatMap { i -> [Layer.Shape] in
                let t = Double(i) / 5
                return [(place(t, 1 - t, 0), place(t, 0, 1 - t)), (place(1 - t, t, 0), place(0, t, 1 - t)), (place(1 - t, 0, t), place(0, 1 - t, t))].map {
                    Layer.Shape(id: "grid\(i)", steps: Geometry.polyline([$0.0, $0.1]), line: Paint(.stroke), stroke: .hairline)
                }
            } + [Layer.Shape(id: "simplex", steps: Geometry.polyline([place(1, 0, 0), place(0, 1, 0), place(0, 0, 1)], closed: true), line: Paint(.label))]))
            b.add(.labels([
                Layer.Label(text: parts[0], x: at(0.5), y: at(h), anchor: .above, distance: 4), Layer.Label(text: parts[1], x: at(0), y: at(0), anchor: .leading, distance: 5), Layer.Label(text: parts[2], x: at(1), y: at(0), anchor: .trailing, distance: 5),
            ]))
            let data = try input.rows.map { place(try $0.number("a"), try $0.number("b"), try $0.number("c")) }
            coincident(&b, data)
            b.add(.points(markers(data, id: "row", radius: 4)))
            b.add(.labels(try zip(input.rows, data).map { Layer.Label(text: try $0.text("id"), x: at($1.x), y: at($1.y), role: .nodeLabel, anchor: .trailing, distance: 6) }))
            for (row, p) in zip(input.rows, data) { b.item(try row.text("id"), try zip(["a", "b", "c"], parts).map { "\($1) \(b.text(((try row.number($0)) * 1000).rounded() / 10)) %" }.joined(separator: ", "), x: at(p.x), y: at(p.y)) }
            return b.done()
        },
        "multivariate-observations/vector-arrows/paired-displacement-arrows": { input in
            try input.unique("id")
            let head = try input.points("headLength")
            var b = Builder(input, .series)
            b.note("Arrows run \(try input.text("pairMeaning")); the angle on screen depends on both scales")
            b.panel(x: Builder.roomy(try b.values(try input.text("xUnit"), try input.rows.flatMap { [try $0.number("x1"), try $0.number("x2")] }), below: 0.06, above: 0.06),
                    y: Builder.roomy(try b.values(try input.text("yUnit"), try input.rows.flatMap { [try $0.number("y1"), try $0.number("y2")] }), below: 0.17, above: 0.17))
            for row in input.rows {
                let a = PlanPoint(try row.number("x1"), try row.number("y1")), c = PlanPoint(try row.number("x2"), try row.number("y2")), name = try row.text("id")
                b.add(.points([Layer.Point(id: "start\(row.index)", x: at(a.x), y: at(a.y), radius: 3, symbol: a == c ? .diamond : .circle, paint: Paint(.area))]))
                if a == c { b.diagnose(.invisible, "\(name) does not move and is drawn as a diamond") } else {
                    b.add(.arrows([Layer.Arrow(id: "row\(row.index)", fromX: at(a.x), fromY: at(a.y), toX: at(c.x), toY: at(c.y), paint: Paint(.area), head: head)]))
                }
                b.add(.labels([Layer.Label(text: name, x: at(a.x), y: at(a.y), role: .edgeLabel, anchor: c.y < a.y ? .above : .below, distance: 5)]))
                b.item(row, x: at(c.x), y: at(c.y))
            }
            return b.done()
        },
        "indexed-series/bar/radial-seasonal-bars": { input in
            try input.unique("phase")
            let cycle = try input.number("cycle"), first = try input.number("firstPhase"), unit = try input.text("unit")
            guard cycle == cycle.rounded(), (2...366).contains(cycle) else { throw input.declaration("cycle", "a cycle has 2 to 366 whole phases") }
            guard first == first.rounded() else { throw input.declaration("firstPhase", "the first phase is a whole number") }
            for row in input.rows {
                let p = try row.integer("phase")
                guard Double(p) >= first, Double(p) < first + cycle else { throw row.issue(.range, "the phase lies outside the declared cycle", "phase") }
                guard try row.number("value") >= 0 else { throw row.issue(.range, "bars on a radial baseline are never negative", "value") }
            }
            var b = Builder(input, .polar)
            let scale = rings(b, try input.rows.map { try $0.number("value") }.max() ?? 0, unit: unit)
            let hole = 0.25, radius = { (v: Double) in hole + (1 - hole) * v / scale.limit }
            b.note("Length from the inner circle shows \(unit); phases run clockwise from the top")
            let present = Set(try input.rows.map { try $0.integer("phase") }), all = (0..<Int(cycle)).map { Int(first) + $0 }
            b.diagnose(.missing, all.filter { !present.contains($0) }.map(String.init), "no value for phase")
            let turn = 360 / cycle, step = (all.count + 11) / 12
            let marks = [(radius: hole, label: "0")] + scale.rings.map { (radius: hole + (1 - hole) * $0.radius, label: $0.label) }
            polarFrame(&b, rings: marks, spokes: all.enumerated().map { (Double($0) * turn, $0 % step == 0 ? String($1) : "") })
            b.add(.shapes(try input.rows.filter { try $0.number("value") > 0 }.map {
                let middle = Double(try $0.integer("phase") - Int(first)) * turn
                return Layer.Shape(id: "row\($0.index)", steps: Geometry.wedge(from: middle - turn * 0.4, to: middle + turn * 0.4, inner: hole, outer: radius(try $0.number("value"))), fill: Paint(.area, opacity: 0.85))
            }))
            // The inner circle is the baseline named in the note. A zero there would cover the sectors.
            b.add(scaleLabels(Array(marks.dropFirst()), bearing: turn / 2))
            for row in input.rows {
                let p = Geometry.polar(Double(try row.integer("phase") - Int(first)) * turn, radius(try row.number("value")))
                b.item(row, x: at(p.x), y: at(p.y))
            }
            return b.done()
        },
        "indexed-series/directional/directional-line-profile": { input in
            try input.increasing(input.rows, "bearing")
            guard try input.text("bearingConvention").lowercased().hasPrefix("north clockwise") else { throw ChartIssue(.unsupported, "bearings are degrees clockwise from north", path: "/context/bearingConvention") }
            guard input.rows.count >= 3 else { throw ChartIssue(.incomplete, "a directional profile needs at least three bearings", path: "/data") }
            let bearings = try input.rows.map { try $0.number("bearing") }, unit = try input.text("unit")
            var b = Builder(input, .polar)
            b.note("Radius shows \(unit); missing values: \(try input.text("missingPolicy"))")
            let scale = rings(b, try input.rows.map { try $0.number("magnitude") }.max() ?? 0, unit: unit)
            polarFrame(&b, rings: scale.rings, spokes: compass)
            let data = try input.rows.map { Geometry.polar(try $0.number("bearing"), try $0.number("magnitude") / scale.limit) }
            // A step wider than one and a half regular steps is a missing sector.
            let steps = bearings.indices.map { i in i + 1 < bearings.count ? bearings[i + 1] - bearings[i] : bearings[0] + 360 - bearings[i] }
            let regular = steps.min() ?? 360
            let joined = steps.map { $0 <= regular * 1.5 }
            if joined.allSatisfy(\.self) {
                b.add(.shapes([Layer.Shape(id: "profile", steps: Geometry.polyline(data, closed: true), fill: Paint(.area, opacity: 0.15), line: Paint(.area))]))
            } else {
                b.diagnose(.missing, joined.indices.filter { !joined[$0] }.map { "after \(b.text(bearings[$0]))°" }, "missing bearings interrupt the line")
                b.add(.shapes(joined.indices.filter { joined[$0] }.map { Layer.Shape(id: "piece\($0)", steps: Geometry.polyline([data[$0], data[($0 + 1) % data.count]]), line: Paint(.area)) }))
            }
            b.add(scaleLabels(scale.rings, bearing: 22.5))
            b.add(.points(markers(data, id: "row", radius: 3)))
            for (row, p) in zip(input.rows, data) { b.item(row, x: at(p.x), y: at(p.y)) }
            return b.done()
        },
        "indexed-series/funnel/ordered-stage-funnel": { input in try funnel(input, target: false) },
        "indexed-series/funnel/stage-funnel-comparison": { input in try funnel(input, target: true) },
        "indexed-series/line/weighted-series-path": { input in
            try input.increasing(input.rows, "x")
            try needsTwo(input.rows, "a path")
            let mode = try input.text("segmentWeight")
            guard ["source", "target", "mean"].contains(mode) else { throw input.declaration("segmentWeight", "segmentWeight is source, target or mean") }
            let weights = try input.rows.map { row -> Double in
                let w = try row.number("weight")
                guard w >= 0 else { throw row.issue(.range, "a weight is never negative", "weight") }
                return w
            }
            let data = try points(input.rows, "x", "y")
            let segments = data.indices.dropLast().map { i in mode == "source" ? weights[i] : mode == "target" ? weights[i + 1] : weights[i] / 2 + weights[i + 1] / 2 }
            let largest = segments.max() ?? 0
            var b = Builder(input, .series)
            b.note("Line width shows the \(mode) weight of each segment; the widest is \(b.text(largest))")
            b.panel(x: try b.values("x", data.map(\.x)), y: try b.values("y", data.map(\.y)))
            b.diagnose(.invisible, segments.indices.filter { segments[$0] == 0 }.map { "\($0 + 1)" }, "zero weight has no line, segment")
            // One outline per segment keeps the width linear in the weight.
            b.add(.shapes(segments.indices.filter { segments[$0] > 0 }.map { i in
                Layer.Shape(id: "segment\(i)", steps: Geometry.polyline([data[i], data[i + 1]]), line: Paint(.area), stroke: Stroke(width: 9 * segments[i] / largest))
            }))
            b.add(.points(markers(data, id: "row", radius: 2, role: .label)))
            for (row, p) in zip(input.rows, data) { b.item(row, x: at(p.x), y: at(p.y)) }
            return b.done()
        },
    ]

    /// Entities that share one complete, declared set of axes.
    static func profiles(_ input: Input, entity: String) throws -> (axes: [String], groups: [(name: String, rows: [Row])]) {
        try input.unique(entity, "axis")
        let axes = try input.declaredList("axisOrder")
        guard axes.count >= 2 else { throw input.declaration("axisOrder", "at least two dimensions are required") }
        let groups = try input.groups(entity).map { group in
            for row in group.rows where try row.integer("axis") >= axes.count { throw row.issue(.order, "the axis is not in axisOrder", "axis") }
            guard group.rows.count == axes.count else { throw group.rows[0].issue(.incomplete, "'\(group.name)' has \(group.rows.count) of \(axes.count) axes", "axis") }
            return (name: group.name, rows: try group.rows.sorted { try $0.number("axis") < $1.number("axis") })
        }
        return (axes, groups)
    }

    static func funnel(_ input: Input, target: Bool) throws -> ChartPlan {
        try input.unique("stage")
        let order = try input.list("order"), unit = try input.text("unit")
        try input.covers(order, "order", field: "stage")
        let rows = try order.compactMap { name in try input.rows.first { try $0.text("stage") == name } }
        for row in rows {
            for field in target ? ["value", "target"] : ["value"] where try row.number(field) < 0 { throw row.issue(.range, "a width is never negative", field) }
        }
        let widths = try rows.map { try $0.number("value") }, targets = target ? try rows.map { try $0.number("target") } : []
        let largest = (widths + targets).max() ?? 0
        guard largest > 0 else { throw ChartIssue(.sum, "a funnel needs a positive stage", path: "/data") }
        var b = Builder(input, .categorical)
        b.note(target ? "Width shows \(unit); both widths share one centre line and one scale" : "Width shows \(unit); no conversion rate is derived")
        // Lanes instead of a category axis, because connecting outlines need positions between the stages.
        b.panel(x: b.frame(-largest * 0.56, largest * 0.56), y: b.lanes("", order, pad: 0.55))
        if !target {
            b.add(.shapes(widths.indices.dropLast().map { i in
                let y = 0.0 - Double(i)
                return Layer.Shape(id: "link\(i)", steps: Geometry.polyline([PlanPoint(-widths[i] / 2, y - 0.35), PlanPoint(widths[i] / 2, y - 0.35), PlanPoint(widths[i + 1] / 2, y - 0.65), PlanPoint(-widths[i + 1] / 2, y - 0.65)], closed: true), fill: Paint(.area, opacity: 0.25))
            }))
        }
        b.add(.blocks(widths.indices.filter { widths[$0] > 0 }.map { Layer.Block(id: "row\(rows[$0].index)", x1: -widths[$0] / 2, x2: widths[$0] / 2, y1: -0.35 - Double($0), y2: 0.35 - Double($0), paint: Paint(.area)) }))
        b.diagnose(.invisible, zip(order, widths).filter { $1 == 0 }.map(\.0), "zero has no width")
        if target {
            // The dashes run over bars of any colour, so a wider line of the background colour lies beneath them.
            b.add(.shapes(targets.indices.flatMap { i in
                let y = 0.0 - Double(i), t = targets[i] / 2
                let steps = Geometry.polyline([PlanPoint(-t, y - 0.42), PlanPoint(t, y - 0.42), PlanPoint(t, y + 0.42), PlanPoint(-t, y + 0.42)], closed: true)
                return [Layer.Shape(id: "target\(i):halo", steps: steps, line: Paint(.background), stroke: Stroke(width: 4)), Layer.Shape(id: "target\(i)", steps: steps, line: Paint(.label), stroke: .dashed)]
            }))
            b.legend = [LegendEntry(label: "Observed", paint: Paint(.area), swatch: .fill), LegendEntry(label: "Target", paint: Paint(.label), swatch: .line(.dashed))]
        }
        b.add(.labels(widths.indices.map { i in
            Layer.Label(text: target ? "\(b.text(widths[i])) of \(b.text(targets[i]))" : b.text(widths[i]), x: at(0), y: at(0.0 - Double(i)), paint: Paint(widths[i] > largest * 0.15 ? .contrast(on: .area) : .label))
        }))
        for (i, row) in rows.enumerated() { b.item(row, x: at(0), y: at(0.0 - Double(i)), extra: target ? "difference \(input.format.signed(widths[i] - targets[i]))" : nil) }
        return b.done()
    }
}
