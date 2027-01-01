// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import DiagramKit
import Foundation

extension ChartScenePainter {
    // MARK: Elements

    /// IDs from the names in the data. Where these are not enough, the place tells the items apart, and a number only where that is the same too.
    static func ids(_ plan: ChartPlan) -> [DiagramElementID] {
        func text(_ value: PlanValue, _ item: ChartItem) -> [String] {
            switch value {
            case .category(let name): item.names.contains(name) ? [] : [name]
            case .number(let number): [plan.numberFormat.exact(number)]
            }
        }
        let names = plan.items.map(\.names), wide = plan.items.map { $0.names + text($0.x, $0) }, full = plan.items.map { $0.names + text($0.x, $0) + text($0.y, $0) }
        for keys in [names, wide, full] where Set(keys).count == keys.count && !keys.contains([]) { return keys.map { .init("mark", keys: $0) } }
        var counts: [[String]: Int] = [:]
        return full.map { keys in
            counts[keys, default: 0] += 1
            return .init("mark", keys: keys + (counts[keys] == 1 ? [] : ["#\(counts[keys] ?? 0)"]))
        }
    }

    /// Bars that say their value by their length alone, in the unit of the axis.
    var measuresBars: Bool { ["keyed-measures/bar/", "indexed-series/rank-frames/", "indexed-series/bar/combined-period-series"].contains(where: plan.selector.hasPrefix) }

    /// The item that a mark was made for. Marks carry the number of their row, its place in the list or a name.
    func item(_ mark: String, _ panel: Int) -> Int? {
        let kind = mark.prefix { $0.isLetter }, rest = mark.dropFirst(kind.count)
        if let number = Int(rest.prefix { $0.isNumber }) {
            if kind == "row" { return plan.items.firstIndex { $0.row == number && $0.panel == panel } ?? (plan.items.contains { $0.row != nil } ? nil : plan.items.indices.contains(number) ? number : nil) }
            if ["capacity", "target", "halo", "group", "bin", "before", "start", "site", "sample", "ring"].contains(kind), plan.items.indices.contains(number) { return number }
        }
        guard let colon = mark.firstIndex(of: ":") else { return nil }
        let name = mark[mark.index(after: colon)...].split(separator: "#").first.map(String.init) ?? ""
        return plan.items.firstIndex { $0.names == [name] && $0.panel == panel }
    }

    /// The item at exactly this place.
    private func item(x: PlanValue, y: PlanValue, _ panel: Int, _ role: ColorRole, _ series: Substring) -> Int? {
        let all = plan.items.indices.filter { plan.items[$0].panel == panel && plan.items[$0].x == x && plan.items[$0].y == y }
        // Points of several series may share a place.
        return all.first { plan.items[$0].names.contains(String(series)) } ?? all.first
    }

    /// The line or area of a series that the data names.
    private mutating func series(_ mark: String, _ role: ColorRole, _ panel: Int) -> DiagramElementID? {
        let name = String(mark.split(separator: "#").first ?? "")
        guard plan.legend.contains(where: { $0.label == name }) || plan.items.contains(where: { $0.names.contains(name) }) else { return nil }
        let id = DiagramElementID("series", name)
        if seen.insert(id).inserted {
            elements.append(.init(id, role: "series", label: name, related: zip(plan.items, ids).filter { $0.0.names.contains(name) }.map(\.1)))
        }
        return id
    }

    /// The uppermost mark at a place.
    func element(at point: PlanPoint, _ marks: [Mark]) -> DiagramElementID? {
        let spot = PlanRect(x: point.x, y: point.y, width: 0, height: 0)
        return (marks.first { $0.box.contains(spot) } ?? marks.first { $0.box.grown(0.5).contains(spot) })?.id
    }

    /// Every item of the data that has no element yet. One without a mark of its own, such as a value on a line, takes the pointer around its place.
    mutating func itemElements(_ panel: Int, _ t: PlotTransform, _ marks: [Mark]) -> [Mark] {
        var boxes: [DiagramElementID: PlanRect] = [:], added: [Mark] = []
        for mark in marks { boxes[mark.id] = boxes[mark.id].map { Self.union($0, mark.box) } ?? mark.box }
        let own = plan.items.indices.filter { plan.items[$0].panel == panel && !seen.contains(ids[$0]) }
        let places = own.map { t.point(plan.items[$0].x, plan.items[$0].y) }, reach = reach(places.compactMap(\.self))
        for (i, place) in zip(own, places) {
            let item = plan.items[i], id = ids[i], box = boxes[id]
            var element = DiagramElement(id, role: "mark", label: item.names.isEmpty ? item.value : item.names.joined(separator: ", "), value: item.names.isEmpty ? nil : item.value, hint: item.hint)
            if let place, box.map({ max($0.width, $0.height) < 2 * reach }) ?? true {
                let half = max(reach, box.map { max($0.width, $0.height) / 2 } ?? 0)
                element.hitArea = .outline(.ellipse(.init(x: place.x - half, y: place.y - half, width: 2 * half, height: 2 * half)))
            }
            if box == nil {
                guard let place else { continue }
                // Seen only while it is selected.
                let spot = PlanRect(x: place.x - 4, y: place.y - 4, width: 8, height: 8)
                nodes.append(.shape(.init(.ellipse(.init(spot)), fill: .color(colors.color(.background, opacity: 0)), element: id)))
                added.append(.init(id: id, box: spot, role: .background, key: nil))
            }
            seen.insert(id)
            elements.append(element)
        }
        return added
    }

    /// How far from its place an item takes the pointer, so that neighbours don't cover each other.
    private func reach(_ places: [PlanPoint]) -> Double {
        guard places.count <= 400 else { return 4 }
        var nearest = Double.infinity
        for (i, a) in places.enumerated() {
            for b in places[(i + 1)...] where a != b { nearest = min(nearest, ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()) }
        }
        return min(10, max(4, nearest / 2))
    }

    private static func union(_ a: PlanRect, _ b: PlanRect) -> PlanRect {
        let (x, y) = (min(a.x, b.x), min(a.y, b.y))
        return PlanRect(x: x, y: y, width: max(a.maxX, b.maxX) - x, height: max(a.maxY, b.maxY) - y)
    }

    // MARK: Layers

    /// Shapes, arrows and pictures lie behind the marks, unless they follow bars, areas or lines. Lines of the axes lie behind everything.
    mutating func layers(_ panel: Panel, _ index: Int, _ t: PlotTransform, grid: [(from: PlanPoint, to: PlanPoint)]) -> [Mark] {
        var below: [Layer] = [], native: [Layer] = [], above: [Layer] = []
        for layer in panel.layers {
            switch layer {
            case .labels: break
            case .shapes, .arrows, .images: if native.contains(where: { if case .points = $0 { false } else { true } }) { above.append(layer) } else { below.append(layer) }
            default: native.append(layer)
            }
        }
        var marks: [Mark] = []
        if look.isNative {
            for case .rules(let rules) in native { for rule in rules where isBaseline(rule) { baseline(rule, t, grid: grid) } }
        }
        for layer in below + native + above {
            switch layer {
            case .bars(let bars, let horizontal): marks += self.bars(bars, horizontal, panel, index, t)
            case .cells(let cells): marks += self.cells(cells, index, t)
            case .blocks(let blocks): marks += self.blocks(blocks, panel, index, t)
            case .lines(let lines): marks += self.lines(lines, index, t)
            case .areas(let areas): marks += self.areas(areas, index, t)
            case .points(let points): marks += self.points(points, panel, index, t)
            case .rules(let rules): for rule in rules where !(look.isNative && isBaseline(rule)) { self.rule(rule, index, t) }
            case .sectors(let sectors): marks += self.sectors(sectors, index, t.frame)
            case .shapes(let shapes): marks += self.shapes(shapes, index, t)
            case .arrows(let arrows): marks += self.arrows(arrows, index, t)
            case .images(let images): marks += self.images(images, index, t)
            case .labels: break
            }
        }
        return marks
    }

    /// Zero, or another number that marks stand on.
    private func isBaseline(_ rule: Layer.Rule) -> Bool {
        guard case .number = rule.at else { return false }
        return rule.paint.role == .muted && rule.paint.opacity == 1 && rule.stroke == .theme
    }

    private func ends(_ rule: Layer.Rule, _ t: PlotTransform) -> [PlanPoint]? {
        let frame = t.frame
        switch rule.direction {
        case .horizontal:
            guard let y = t.y(rule.at) else { return nil }
            return [PlanPoint(rule.from.flatMap { t.x(.number($0)) } ?? frame.x, y), PlanPoint(rule.to.flatMap { t.x(.number($0)) } ?? frame.maxX, y)]
        case .vertical:
            guard let x = t.x(rule.at) else { return nil }
            return [PlanPoint(x, rule.from.flatMap { t.y(.number($0)) } ?? frame.maxY), PlanPoint(x, rule.to.flatMap { t.y(.number($0)) } ?? frame.y)]
        }
    }

    /// The baseline is a line of the grid like the others, and drawn where the grid has none.
    private mutating func baseline(_ rule: Layer.Rule, _ t: PlotTransform, grid: [(from: PlanPoint, to: PlanPoint)]) {
        guard let line = ends(rule, t) else { return }
        let isDrawn = grid.contains { rule.direction == .horizontal ? abs($0.from.y - line[0].y) + abs($0.to.y - line[0].y) < 0.01 : abs($0.from.x - line[0].x) + abs($0.to.x - line[0].x) < 0.01 }
        guard let width = theme.host?.lineWidth.map({ _ in theme.strokeWidthPoints }) ?? (isDrawn ? nil : look.line.width) else { return }
        stroke(line, look.line.role, opacity: look.line.opacity, width: width)
    }

    private mutating func rule(_ rule: Layer.Rule, _ panel: Int, _ t: PlotTransform) {
        guard let line = ends(rule, t) else { return }
        nodes.append(.shape(.init(.path(Self.commands(line)), stroke: stroke(rule.stroke, rule.paint))))
    }

    func stroke(_ stroke: ChartGraphicsCore.Stroke, _ paint: Paint, isRound: Bool = false) -> SceneStroke {
        let width = stroke.width ?? theme.strokeWidthPoints
        // Round ends go with round corners. They would close the gaps of a dashed line.
        return .init(colors.color(paint.role, opacity: paint.opacity), width: width, dash: stroke.dash.map { $0 * max(1, width) }, cap: isRound && look.tiles != nil && stroke.dash.isEmpty ? .round : .butt)
    }

    private func length(_ extent: Extent, _ band: Double) -> Double {
        switch extent {
        // Full cells keep a hairline of background between them, or the gap of the style.
        case .ratio(1): band - 2 * ((look.tiles?.gap ?? 0) > 0 ? MarkGaps.inset(look.tiles?.gap ?? 0, length: band) : 0.5)
        case .ratio(let ratio): band * ratio
        case .points(let points): points
        case .inset(let inset): band - 2 * inset
        }
    }

    private mutating func cells(_ cells: [Layer.Cell], _ panel: Int, _ t: PlotTransform) -> [Mark] {
        cells.compactMap { cell in
            guard let p = t.point(cell.x, cell.y) else { return nil }
            let width = max(0, length(cell.width, t.unit.x)), height = max(0, length(cell.height, t.unit.y)), box = PlanRect(x: p.x - width / 2, y: p.y - height / 2, width: width, height: height)
            return tile(cell.id, box, look.tiles?.corner(width, height, tiled: true) ?? 0, cell.paint, nil, panel)
        }
    }

    private mutating func tile(_ name: String, _ box: PlanRect, _ radius: Double, _ paint: Paint, _ key: String?, _ panel: Int, isFlat: Bool = false) -> Mark? {
        let id = item(name, panel).map { ids[$0] }
        nodes.append(.shape(.init(.rect(.init(box), corners: .init(radius)), fill: colors.fill(paint, box: box, isFlat: isFlat), element: id)))
        return id.map { .init(id: $0, box: box, role: paint.role, key: nil) }
    }

    /// Blocks that stand on a baseline like columns.
    private var hasColumns: Bool { look.isNative && (plan.selector.contains("/histogram/") || plan.selector.hasSuffix("/temporal-period-column")) }

    private mutating func blocks(_ blocks: [Layer.Block], _ whole: Panel, _ panel: Int, _ t: PlotTransform) -> [Mark] {
        // Stacked columns have a layer each.
        let all = whole.layers.flatMap { if case .blocks(let own) = $0 { own } else { [Layer.Block]() } }, first = all.firstIndex { $0 == blocks.first } ?? 0
        let sides = hasColumns ? Array(MarkGaps.touching(all)[first..<first + blocks.count]) : MarkGaps.touching(blocks)
        var marks: [Mark] = []
        for (block, side) in zip(blocks, sides) {
            guard let p = t.point(PlanPoint(block.x1, block.y1)), let q = t.point(PlanPoint(block.x2, block.y2)) else { continue }
            var (left, right, top, bottom) = (min(p.x, q.x), max(p.x, q.x), min(p.y, q.y), max(p.y, q.y))
            guard let tiles = look.tiles else {
                let box = PlanRect(x: left, y: top, width: right - left, height: bottom - top)
                if let mark = tile(block.id, box, 0, block.paint, block.key, panel) { marks.append(mark) }
                // Lines in the colour of the background separate neighbours without changing any extent.
                if block.outlined { nodes.append(.shape(.init(.rect(.init(box)), stroke: .init(colors.color(.background), width: 0.75)))) }
                continue
            }
            let width = right - left, height = bottom - top
            if block.outlined {
                let x = MarkGaps.inset(tiles.gap, length: width), y = MarkGaps.inset(hasColumns ? look.gap : tiles.gap, length: height)
                if side.x1 { left += x }
                if side.x2 { right -= x }
                if side.y2 { top += y }
                if side.y1 { bottom -= hasColumns && look.gap == 0 && block.paint.opacity == 1 ? -0.5 : y }
            } else if finish.refinesMarks, block.paint.opacity == 1 {
                // Half a point under the next block closes the seam between them.
                if side.x2 { right += 0.5 }
                if side.y1 { bottom += 0.5 }
            }
            let box = PlanRect(x: left, y: top, width: max(0, right - left), height: max(0, bottom - top))
            if hasColumns, block.outlined {
                let radius = side.y2 ? 0 : min(look.radius ?? 2, box.width / 2, box.height / 2), id = item(block.id, panel).map { ids[$0] }
                nodes.append(.shape(.init(look.outline(box, .init(topLeft: radius, topRight: radius)), fill: colors.fill(block.paint, box: box), element: id)))
                if let id { marks.append(.init(id: id, box: box, role: block.paint.role, key: nil)) }
            } else if let mark = tile(block.id, box, block.outlined ? tiles.corner(width, height, tiled: true) : 0, block.paint, block.key, panel, isFlat: !block.outlined && finish.refinesMarks && block.paint.opacity == 1) {
                marks.append(mark)
            }
        }
        return marks
    }

    private mutating func lines(_ lines: [Layer.Line], _ panel: Int, _ t: PlotTransform) -> [Mark] {
        for line in lines {
            let points = line.points.compactMap(t.point), id = series(line.id, line.paint.role, panel) ?? item(line.id, panel).map { ids[$0] }
            guard points.count > 1 else { continue }
            nodes.append(.shape(.init(.path(Self.commands(points)), stroke: stroke(line.stroke, line.paint, isRound: true), element: id)))
        }
        return lines.compactMap { line in
            let id = DiagramElementID("series", String(line.id.split(separator: "#").first ?? ""))
            // Without a box, so that no text takes the line for its mark.
            return seen.contains(id) ? .init(id: id, box: .init(x: -1, y: -1, width: -1, height: -1), role: line.paint.role, key: nil) : nil
        }
    }

    private mutating func areas(_ areas: [Layer.Area], _ panel: Int, _ t: PlotTransform) -> [Mark] {
        var marks: [Mark] = []
        for area in areas {
            let points = (area.samples.map { PlanPoint($0.x, $0.high) } + area.samples.reversed().map { PlanPoint($0.x, $0.low) }).compactMap(t.point)
            guard points.count > 2, let box = Self.box(points) else { continue }
            let id = series(area.id, area.paint.role, panel)
            nodes.append(.shape(.init(.path(Self.commands(points) + [.close]), fill: colors.fill(area.paint, box: box), element: id)))
            if let id { marks.append(.init(id: id, box: .init(x: -1, y: -1, width: -1, height: -1), role: area.paint.role, key: nil)) }
        }
        return marks
    }

    private mutating func points(_ points: [Layer.Point], _ panel: Panel, _ index: Int, _ t: PlotTransform) -> [Mark] {
        // Nodes of a drawing by position have their names in the labels.
        let labels = panel.layers.flatMap { if case .labels(let labels) = $0 { labels } else { [Layer.Label]() } }
        var marks: [Mark] = []
        for point in points {
            guard let p = t.point(point.x, point.y) else { continue }
            func box(_ grow: Double) -> PlanRect { PlanRect(x: p.x - point.radius - grow, y: p.y - point.radius - grow, width: 2 * (point.radius + grow), height: 2 * (point.radius + grow)) }
            var id = (item(point.id, index) ?? item(x: point.x, y: point.y, index, point.paint.role, point.id.split(separator: "#").first ?? "")).map { ids[$0] }
            if id == nil, point.id.hasPrefix("node") {
                let number = Int(point.id.dropFirst(4)), name = number.flatMap { labels.indices.contains($0) ? labels[$0].text : nil } ?? String(point.id.dropFirst(5))
                let node = DiagramElementID("node", name)
                if seen.insert(node).inserted {
                    elements.append(.init(node, role: "node", label: name, hitArea: .outline(.ellipse(.init(box(max(2, 8 - point.radius))))))) 
                }
                id = node
            }
            if id == nil { id = series(point.id, point.paint.role, index) }
            if point.outlined { nodes.append(Self.symbol(point.symbol, box(point.paint.role.isQuantitative ? 2 : 1), .color(colors.color(.background)), id)) }
            // The middle of a diverging scale is almost the colour of a light page, its ends that of a dark one.
            if point.paint.role.isQuantitative { nodes.append(Self.symbol(point.symbol, box(1), .color(colors.color(.muted)), id)) }
            // A circle that the legend shows as a filled swatch takes the pattern of its series too.
            let fill = point.key == nil ? .color(colors.color(point.paint.role, opacity: point.paint.opacity)) : colors.fill(point.paint, box: box(0), isFlat: true)
            nodes.append(Self.symbol(point.symbol, box(0), fill, id))
            if let id { marks.append(.init(id: id, box: box(0), role: point.paint.role, key: nil)) }
        }
        return marks
    }

    /// Symbols that stay distinguishable without colour. All fill the same square.
    static func symbol(_ symbol: PlanSymbol, _ box: PlanRect, _ fill: ScenePaint, _ element: DiagramElementID?) -> SceneNode {
        func polygon(_ points: [(Double, Double)]) -> SceneOutline { .path(commands(points.map { PlanPoint(box.x + $0.0 * box.width, box.y + $0.1 * box.height) }) + [.close]) }
        let plus: [(Double, Double)] = [(0.36, 0), (0.64, 0), (0.64, 0.36), (1, 0.36), (1, 0.64), (0.64, 0.64), (0.64, 1), (0.36, 1), (0.36, 0.64), (0, 0.64), (0, 0.36), (0.36, 0.36)]
        let outline: SceneOutline = switch symbol {
        case .circle: .ellipse(.init(box))
        case .square: .rect(.init(box.grown(-0.06 * box.width)))
        case .triangle: polygon([(0.5, 0), (1, 1), (0, 1)])
        case .triangleDown: polygon([(0, 0), (1, 0), (0.5, 1)])
        case .diamond: polygon([(0.5, 0), (1, 0.5), (0.5, 1), (0, 0.5)])
        case .plus: polygon(plus)
        case .cross: polygon(plus.map { x, y in (0.5 + (x - y) * 0.5.squareRoot(), 0.5 + (x + y - 1) * 0.5.squareRoot()) })
        case .ring: .path(circle(box) + circle(box.grown(-max(1, box.width * 0.22))))
        }
        var shape = SceneShape(outline, fill: fill, element: element)
        shape.isEvenOdd = symbol == .ring
        return .shape(shape)
    }

    private static func circle(_ box: PlanRect) -> [SceneOutline.Command] {
        let r = box.width / 2
        return arc(PlanPoint(box.x + r, box.y + r), r, from: 0, to: 1, starts: true) + [.close]
    }

    /// A part of a circle, in turns clockwise from the top.
    private static func arc(_ center: PlanPoint, _ radius: Double, from: Double, to: Double, starts: Bool = false) -> [SceneOutline.Command] {
        func at(_ turn: Double) -> (x: Double, y: Double, dx: Double, dy: Double) { (sin(turn * 2 * .pi), -cos(turn * 2 * .pi), cos(turn * 2 * .pi), sin(turn * 2 * .pi)) }
        let count = max(1, Int((abs(to - from) * 8).rounded(.up))), step = (to - from) / Double(count), handle = 4.0 / 3 * tan(step * .pi / 2)
        func point(_ p: (x: Double, y: Double, dx: Double, dy: Double), _ k: Double) -> ScenePoint { .init(x: center.x + radius * (p.x + k * p.dx), y: center.y + radius * (p.y + k * p.dy)) }
        return (starts ? [.move(point(at(from), 0))] : []) + (0..<count).map { i in
            let a = at(from + Double(i) * step), b = at(from + Double(i + 1) * step)
            return .curve(point(a, handle), point(b, -handle), to: point(b, 0))
        }
    }

    /// One full turn clockwise from the top. The gap between two sectors is as wide inside as outside.
    private mutating func sectors(_ sectors: [Layer.Sector], _ panel: Int, _ frame: PlanRect) -> [Mark] {
        let center = PlanPoint(frame.x + frame.width / 2, frame.y + frame.height / 2), whole = min(frame.width, frame.height) / 2
        let inset = sectors.count > 1 ? max(0.75, (look.tiles?.gap ?? 0) / 2) : 0
        var marks: [Mark] = []
        for sector in sectors {
            let outer = sector.outer * whole, inner = sector.inner * whole, span = sector.end - sector.start
            func at(_ turn: Double, _ r: Double) -> ScenePoint { .init(x: center.x + r * sin(turn * 2 * .pi), y: center.y - r * cos(turn * 2 * .pi)) }
            // The angle that the gap takes at a radius.
            func give(_ r: Double) -> Double { r > inset ? min(span / 2, asin(inset / r) / (2 * .pi)) : span / 2 }
            var path: [SceneOutline.Command]
            if span >= 1 - 1e-9 {
                path = Self.arc(center, outer, from: 0, to: 1, starts: true) + [.close] + (inner > 0 ? Self.arc(center, inner, from: 0, to: 1, starts: true) + [.close] : [])
            } else {
                let arcLength = (span - 2 * give(outer)) * 2 * .pi * outer, wanted = (look.tiles?.radius ?? 0) * 2 / 3
                let low = inner > 0 ? inner : min(outer, inset / max(1e-6, sin(min(span, 0.5) * .pi))), innerLength = (span - 2 * give(low)) * 2 * .pi * low
                let big = max(0, min(wanted, (outer - low) / 2, arcLength / 2)), small = inner > 0 ? max(0, min(wanted, (outer - low) / 2, innerLength / 2)) : 0
                func turn(_ length: Double, _ r: Double) -> Double { r > 0 ? length / (2 * .pi * r) : 0 }
                /// A rounded corner from one point to another, with the corner itself as the handle.
                func corner(_ from: ScenePoint, _ tip: ScenePoint, _ to: ScenePoint) -> SceneOutline.Command {
                    let k = 0.5523
                    func toward(_ p: ScenePoint) -> ScenePoint { .init(x: p.x + k * (tip.x - p.x), y: p.y + k * (tip.y - p.y)) }
                    return .curve(toward(from), toward(to), to: to)
                }
                let a = sector.start + give(outer), b = sector.end - give(outer), c = sector.end - give(low), d = sector.start + give(low)
                let sideA = at(sector.start + give(outer - big), outer - big), topA = at(a + turn(big, outer), outer), topB = at(b - turn(big, outer), outer), sideB = at(sector.end - give(outer - big), outer - big)
                path = [.move(sideA), corner(sideA, at(a, outer), topA)] + Self.arc(center, outer, from: a + turn(big, outer), to: max(a + turn(big, outer), b - turn(big, outer))) + [corner(topB, at(b, outer), sideB)]
                if inner > 0 {
                    let lowB = at(sector.end - give(low + small), low + small), endB = at(c - turn(small, low), low), endA = at(d + turn(small, low), low), lowA = at(sector.start + give(low + small), low + small)
                    path += [.line(lowB), corner(lowB, at(c, low), endB)] + Self.arc(center, low, from: c - turn(small, low), to: min(c - turn(small, low), d + turn(small, low))) + [corner(endA, at(d, low), lowA), .close]
                } else {
                    path += [.line(at((sector.start + sector.end) / 2, low)), .close]
                }
            }
            let id = item(sector.id, panel).map { ids[$0] }, box = PlanRect(x: center.x - outer, y: center.y - outer, width: 2 * outer, height: 2 * outer)
            var shape = SceneShape(.path(path), fill: colors.fill(sector.paint, box: Self.box(path) ?? box), element: id)
            shape.isEvenOdd = span >= 1 - 1e-9
            nodes.append(.shape(shape))
            if let id, let box = Self.box(path) { marks.append(.init(id: id, box: box, role: sector.paint.role, key: nil)) }
        }
        return marks
    }

    private mutating func shapes(_ shapes: [Layer.Shape], _ panel: Int, _ t: PlotTransform) -> [Mark] {
        var marks: [Mark] = []
        for shape in shapes {
            func place(_ p: PlanPoint) -> ScenePoint { t.point(p).map { ScenePoint($0) } ?? .init(x: 0, y: 0) }
            let path: [SceneOutline.Command] = shape.steps.map { step in
                switch step {
                case .move(let p): .move(place(p))
                case .line(let p): .line(place(p))
                case .curve(let p, let a, let b): .curve(place(a), place(b), to: place(p))
                case .close: .close
                }
            }
            guard let box = Self.box(path) else { continue }
            let id = item(shape.id, panel).map { ids[$0] } ?? series(shape.id, (shape.fill ?? shape.line)?.role ?? .label, panel)
            nodes.append(.shape(.init(.path(path), fill: shape.fill.map { colors.fill($0, box: box) }, stroke: shape.line.map { stroke(shape.stroke, $0) }, element: id)))
            if let id, let paint = shape.fill ?? shape.line { marks.append(.init(id: id, box: shape.fill == nil ? .init(x: -1, y: -1, width: -1, height: -1) : box, role: paint.role, key: nil)) }
        }
        return marks
    }

    private mutating func arrows(_ arrows: [Layer.Arrow], _ panel: Int, _ t: PlotTransform) -> [Mark] {
        var marks: [Mark] = []
        for arrow in arrows {
            guard let from = t.point(arrow.fromX, arrow.fromY), let to = t.point(arrow.toX, arrow.toY), let shape = ArrowGeometry(from: from, to: to, head: arrow.head, trim: arrow.trim) else { continue }
            let id = item(arrow.id, panel).map { ids[$0] }, color = colors.color(arrow.paint.role, opacity: arrow.paint.opacity)
            nodes.append(.shape(.init(.path(Self.commands([shape.start, shape.neck])), stroke: .init(color, width: theme.strokeWidthPoints), element: id)))
            fill([shape.tip, shape.left, shape.right], color, element: id)
            if let id, let box = Self.box([shape.start, shape.tip]) { marks.append(.init(id: id, box: box, role: arrow.paint.role, key: nil)) }
        }
        return marks
    }

    private mutating func images(_ images: [Layer.Image], _ panel: Int, _ t: PlotTransform) -> [Mark] {
        images.compactMap { image in
            guard let p = t.point(PlanPoint(image.x, image.y)) else { return nil }
            let box = PlanRect(x: p.x - image.size / 2, y: p.y - image.size / 2, width: image.size, height: image.size), id = item(image.id, panel).map { ids[$0] }
            // As large as the square allows, without changing the proportions.
            let size = pictures[image.asset]?.pixelSize ?? .init(width: 1, height: 1), scale = image.size / max(size.width, size.height), (width, height) = (size.width * scale, size.height * scale)
            nodes.append(.image(.init(image.asset, frame: .init(x: p.x - width / 2, y: p.y - height / 2, width: width, height: height), element: id)))
            return id.map { .init(id: $0, box: box, role: .label, key: nil) }
        }
    }

    static func box(_ points: [PlanPoint]) -> PlanRect? {
        guard let left = points.map(\.x).min(), let right = points.map(\.x).max(), let top = points.map(\.y).min(), let bottom = points.map(\.y).max() else { return nil }
        return PlanRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    private static func box(_ path: [SceneOutline.Command]) -> PlanRect? {
        var points: [PlanPoint] = []
        for command in path {
            switch command {
            case .move(let p), .line(let p): points.append(PlanPoint(p.x, p.y))
            case .curve(let c, let d, let p):
                guard let a = points.last else { continue }
                for i in 1...8 {
                    let t = Double(i) / 8, u = 1 - t, (e, f, g, h) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
                    points.append(PlanPoint(e * a.x + f * c.x + g * d.x + h * p.x, e * a.y + f * c.y + g * d.y + h * p.y))
                }
            case .close: break
            }
        }
        return box(points)
    }

    // MARK: Texts

    /// The labels of the plan that have room, each on the clearest side of its place.
    func directLabels(_ panel: Panel, _ t: PlotTransform, bounds: PlanRect) -> [LabelLayout.Placed] {
        var labels = panel.layers.flatMap { if case .labels(let labels) = $0 { labels } else { [Layer.Label]() } }
        guard !labels.isEmpty else { return [] }
        if finish.refinesMarks { labels = labels.map { LabelLayout.broken($0, unit: t.unit, measure: typefaces.measure) } }
        // Names beside their marks have no other place. All of them get smaller together, down to three quarters, before one is left out.
        let fixed = labels.indices.filter { !labels[$0].movable && labels[$0].anchor != .center && labels[$0].fit != nil }
        if finish.refinesMarks, let least = fixed.map({ i in
            let size = typefaces.measure(labels[i].text, labels[i].role), fit = labels[i].fit ?? PlanPoint(1, 1)
            return min(fit.x * t.unit.x / max(1, size.width), fit.y * t.unit.y / max(1, size.height))
        }).min(), least < 1 { for i in fixed { labels[i].scale = max(0.75, least * 0.999) } }
        // Half a line of leading may reach into the margin there.
        return LabelLayout.place(labels, in: t, bounds: fixed.isEmpty ? bounds : bounds.grown(4), lines: LabelLayout.lines(of: panel, in: t)) {
            let size = typefaces.measure($0.text, $0.role), scale = $0.scale ?? 1
            return (size.width * scale, size.height * scale)
        }.placed
    }

    mutating func directTexts(_ labels: [LabelLayout.Placed], _ marks: [Mark]) {
        for placed in labels {
            let label = placed.label, frame = placed.frame, middle = PlanPoint(frame.x + frame.width / 2, frame.y + frame.height / 2), element = label.anchor == .center ? element(at: middle, marks.reversed()) : nil
            if let plate = label.backed ? colors.color(.background) : colors.plate(label.paint.role) {
                nodes.append(.shape(.init(.rect(.init(frame)), fill: .color(plate), element: element)))
            }
            text(label.text, label.role, label.paint.role, x: middle.x, top: frame.y, anchor: .center, scale: label.scale ?? 1, element: element)
        }
    }

    /// The names of series at the ends of their lines. They share the edge of the plot.
    mutating func names(_ finished: FinishedPanel, _ t: PlotTransform) {
        guard !finished.names.isEmpty else { return }
        let height = typefaces.measure("0", .legendLabel).height, points = finished.names.map { t.point($0.x, $0.y) ?? PlanPoint(0, 0) }, edge = points.map(\.x).max() ?? 0
        // Without room for all lines of text they stay at their wishes, because no name may disappear.
        let places = LabelSpread.places(points.map(\.y), height: height, low: t.frame.y - height / 2, high: t.frame.maxY + height / 2) ?? points.map(\.y)
        for (name, y) in zip(finished.names, places) {
            let id = DiagramElementID("series", name.text)
            text(name.text, .legendLabel, name.role, x: edge + ChartPlan.endGap + 2, top: y - height / 2, element: seen.contains(id) ? id : nil, tint: colors.name(name.role))
        }
    }
}
