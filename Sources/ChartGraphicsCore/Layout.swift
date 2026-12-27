// SPDX-License-Identifier: Apache-2.0

/// A rectangle in points, y downward.
public struct PlanRect: Hashable, Sendable, Codable {
    public var x: Double, y: Double, width: Double, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        (self.x, self.y, self.width, self.height) = (x, y, width, height)
    }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public func intersects(_ o: PlanRect) -> Bool { x < o.maxX && o.x < maxX && y < o.maxY && o.y < maxY }
    public func contains(_ o: PlanRect) -> Bool { x <= o.x && y <= o.y && o.maxX <= maxX && o.maxY <= maxY }
    public func grown(_ d: Double) -> PlanRect { PlanRect(x: x - d, y: y - d, width: width + 2 * d, height: height + 2 * d) }
}

/// The one mapping between a panel's axes and the measured plot frame, forward and back.
/// Overlays, labels, selection and accessible positions all use it.
public struct PlotTransform: Hashable, Sendable {
    public let x: Axis.Scale
    public let y: Axis.Scale
    public let frame: PlanRect

    public init(panel: Panel, frame: PlanRect) {
        (x, y, self.frame) = (panel.x.scale, panel.y.scale, frame)
    }

    /// 0 at the start of the scale (left, top for categories, bottom for numbers), 1 at its end.
    private static func fraction(_ value: PlanValue, _ scale: Axis.Scale) -> Double? {
        switch (value, scale) {
        case (.number(let v), .number(let a, let b)): (v - a) / (b - a)
        case (.category(let name), .category(let names)): names.firstIndex(of: name).map { (Double($0) + 0.5) / Double(names.count) }
        // Between categories: 0 is the middle of the first one, 0.5 the border to the second.
        case (.number(let v), .category(let names)): names.isEmpty ? nil : (v + 0.5) / Double(names.count)
        default: nil
        }
    }

    public func x(_ value: PlanValue) -> Double? {
        Self.fraction(value, x).map { frame.x + $0 * frame.width }
    }
    /// Categories run downward, numbers upward.
    public func y(_ value: PlanValue) -> Double? {
        Self.fraction(value, y).map { t in
            if case .category = y { return frame.y + t * frame.height }
            return frame.maxY - t * frame.height
        }
    }
    public func point(_ x: PlanValue, _ y: PlanValue) -> PlanPoint? {
        guard let a = self.x(x), let b = self.y(y) else { return nil }
        return PlanPoint(a, b)
    }
    public func point(_ p: PlanPoint) -> PlanPoint? { point(.number(p.x), .number(p.y)) }

    /// Axis values under a location in points. Categories return the band that contains it.
    public func values(at location: PlanPoint) -> (x: PlanValue, y: PlanValue)? {
        func inverse(_ t: Double, _ scale: Axis.Scale) -> PlanValue? {
            guard (0...1).contains(t) else { return nil }
            switch scale {
            case .number(let a, let b): return .number(a + t * (b - a))
            case .category(let names): return names.isEmpty ? nil : .category(names[min(names.count - 1, Int(t * Double(names.count)))])
            }
        }
        guard frame.width > 0, frame.height > 0 else { return nil }
        let down = (location.y - frame.y) / frame.height
        var ty = 1 - down
        if case .category = y { ty = down }
        guard let a = inverse((location.x - frame.x) / frame.width, x), let b = inverse(ty, y) else { return nil }
        return (a, b)
    }

    /// Points per axis unit.
    public var unit: PlanPoint {
        func span(_ scale: Axis.Scale) -> Double {
            switch scale {
            case .number(let a, let b): b - a
            case .category(let names): Double(max(1, names.count))
            }
        }
        return PlanPoint(frame.width / span(x), frame.height / span(y))
    }

    /// The item nearest to a location, at most `reach` points away.
    public func nearest(_ items: [ChartItem], to location: PlanPoint, reach: Double = 40) -> ChartItem? {
        var best: (ChartItem, Double)?
        for item in items {
            guard let p = point(item.x, item.y) else { continue }
            let d = ((p.x - location.x) * (p.x - location.x) + (p.y - location.y) * (p.y - location.y)).squareRoot()
            if d <= reach, d < best?.1 ?? .infinity { best = (item, d) }
        }
        return best?.0
    }
}

/// Places direct labels without overlap. A label without room is reported, never squeezed or hidden silently.
/// Of the sides that are free, a label takes the one where the fewest lines run through its text.
public enum LabelLayout {
    public struct Placed: Hashable, Sendable {
        public let label: Layer.Label
        public let frame: PlanRect
    }

    /// A straight piece of a line in the plot, in points.
    public struct Segment: Hashable, Sendable {
        public let a: PlanPoint, b: PlanPoint
        public init(_ a: PlanPoint, _ b: PlanPoint) { (self.a, self.b) = (a, b) }

        /// How much of the piece lies in a rectangle.
        func length(in r: PlanRect) -> Double {
            let (dx, dy) = (b.x - a.x, b.y - a.y)
            var (from, to) = (0.0, 1.0)
            for (start, step, low, high) in [(a.x, dx, r.x, r.maxX), (a.y, dy, r.y, r.maxY)] {
                if step == 0 {
                    if start <= low || start >= high { return 0 }
                } else {
                    let ends = [(low - start) / step, (high - start) / step].sorted()
                    (from, to) = (max(from, ends[0]), min(to, ends[1]))
                }
            }
            return max(0, to - from) * (dx * dx + dy * dy).squareRoot()
        }
    }

    /// The lines of a panel that would make a text on them hard to read. The outlines of filled shapes are no lines, and the grid is faint enough.
    public static func lines(of panel: Panel, in transform: PlotTransform) -> [Segment] {
        var out: [Segment] = []
        func join(_ points: [PlanPoint?]) {
            for (a, b) in zip(points, points.dropFirst()) { if let a, let b { out.append(Segment(a, b)) } }
        }
        for layer in panel.layers {
            switch layer {
            case .lines(let lines): for line in lines { join(line.points.map(transform.point)) }
            case .arrows(let arrows): for arrow in arrows { join([transform.point(arrow.fromX, arrow.fromY), transform.point(arrow.toX, arrow.toY)]) }
            case .rules(let rules):
                let frame = transform.frame
                for rule in rules {
                    switch rule.direction {
                    case .horizontal:
                        guard case .number(let low, let high) = transform.x, let p = transform.point(.number(rule.from ?? low), rule.at), let q = transform.point(.number(rule.to ?? high), rule.at) else { continue }
                        join([PlanPoint(rule.from == nil ? frame.x : p.x, p.y), PlanPoint(rule.to == nil ? frame.maxX : q.x, q.y)])
                    case .vertical:
                        guard case .number(let low, let high) = transform.y, let p = transform.point(rule.at, .number(rule.from ?? low)), let q = transform.point(rule.at, .number(rule.to ?? high)) else { continue }
                        join([p, q])
                    }
                }
            case .shapes(let shapes):
                for shape in shapes where shape.fill == nil && shape.line != nil && shape.line?.role != .stroke {
                    var path: [PlanPoint] = []
                    func flush() { join(path.map(transform.point)); path = [] }
                    for step in shape.steps {
                        switch step {
                        case .move(let p): flush(); path = [p]
                        case .line(let p): path.append(p)
                        case .curve(let p, let c, let d):
                            guard let a = path.last else { continue }
                            // Eight straight pieces stay within a point of any arc that is drawn here.
                            for i in 1...8 {
                                let t = Double(i) / 8, u = 1 - t
                                func mix(_ v: KeyPath<PlanPoint, Double>) -> Double {
                                    u * u * u * a[keyPath: v] + 3 * u * u * t * c[keyPath: v] + 3 * u * t * t * d[keyPath: v] + t * t * t * p[keyPath: v]
                                }
                                path.append(PlanPoint(mix(\.x), mix(\.y)))
                            }
                        case .close: if let first = path.first { path.append(first) }
                        }
                    }
                    flush()
                }
            default: continue
            }
        }
        return out
    }

    public static func place(_ labels: [Layer.Label], in transform: PlotTransform, bounds: PlanRect, lines: [Segment] = [],
                             measure: (Layer.Label) -> (width: Double, height: Double)) -> (placed: [Placed], omitted: [Layer.Label]) {
        var placed: [Placed] = [], omitted: [Layer.Label] = []
        let unit = transform.unit
        for label in labels {
            guard let p = transform.point(label.x, label.y) else { omitted.append(label); continue }
            let size = measure(label)
            if let fit = label.fit, size.width > fit.x * unit.x || size.height > fit.y * unit.y { omitted.append(label); continue }
            let choices = (label.movable ? alternatives(label.anchor) : [label.anchor]).map { box(p, size, $0, label.distance) }.map { label.anchor == .center ? clamped($0, bounds) : $0 }
            // Half a line of leading may touch; the glyphs themselves may not.
            let free = choices.filter { choice in
                bounds.contains(choice) && !placed.contains { $0.frame.grown(-1).intersects(choice.grown(-1)) }
            }.min { crossed($0) < crossed($1) }
            // `min` keeps the first of equals, so the declared side wins unless another one is clearer.
            func crossed(_ choice: PlanRect) -> Double {
                let length = lines.reduce(0) { $0 + $1.length(in: choice.grown(-2)) }
                return length < 1 ? 0 : length
            }
            if let free { placed.append(Placed(label: label, frame: free)) } else { omitted.append(label) }
        }
        return (placed, omitted)
    }

    private static func alternatives(_ anchor: Layer.Label.Anchor) -> [Layer.Label.Anchor] {
        switch anchor {
        case .center: [.center]
        case .above: [.above, .below, .trailing, .leading]
        case .below: [.below, .above, .trailing, .leading]
        case .leading: [.leading, .trailing, .above, .below]
        case .trailing: [.trailing, .leading, .above, .below]
        }
    }

    private static func box(_ p: PlanPoint, _ size: (width: Double, height: Double), _ anchor: Layer.Label.Anchor, _ d: Double) -> PlanRect {
        let (w, h) = size
        let origin: (Double, Double) = switch anchor {
        case .center: (p.x - w / 2, p.y - h / 2)
        case .above: (p.x - w / 2, p.y - d - h)
        case .below: (p.x - w / 2, p.y + d)
        case .leading: (p.x - d - w, p.y - h / 2)
        case .trailing: (p.x + d, p.y - h / 2)
        }
        return PlanRect(x: origin.0, y: origin.1, width: w, height: h)
    }

    private static func clamped(_ r: PlanRect, _ b: PlanRect) -> PlanRect {
        var r = r
        // Only a nudge: a centred label belongs to its position.
        let dx = max(b.x - r.x, 0) - max(r.maxX - b.maxX, 0), dy = max(b.y - r.y, 0) - max(r.maxY - b.maxY, 0)
        if abs(dx) <= 6 { r.x += dx }
        if abs(dy) <= 6 { r.y += dy }
        return r
    }
}

/// How the labels of a horizontal axis fit under the plot.
public enum AxisLabelLayout: Hashable, Sendable {
    case horizontal
    /// Turned by 90 degrees, every label kept.
    case vertical
    /// Every n-th tick of a numeric axis keeps its label; the tick positions stay.
    case thinned(Int)

    public static func choose(_ axis: Axis, widths: [Double], plotWidth: Double, gap: Double = 6) -> AxisLabelLayout {
        guard let widest = widths.max(), widths.count > 1 else { return .horizontal }
        switch axis.scale {
        case .category(let names):
            return widest + gap <= plotWidth / Double(names.count) ? .horizontal : .vertical
        case .number(let a, let b):
            let xs = axis.ticks.map { ($0.value - a) / (b - a) * plotWidth }
            func fits(_ n: Int) -> Bool {
                let kept = stride(from: 0, to: xs.count, by: n).map { ($0, xs[$0]) }
                return zip(kept, kept.dropFirst()).allSatisfy { $1.1 - $0.1 >= (widths[$0.0] + widths[$1.0]) / 2 + gap }
            }
            if fits(1) { return .horizontal }
            // Names must all stay; only numbers can be read between ticks.
            guard axis.isQuantitative else { return .vertical }
            return .thinned((2...max(2, xs.count)).first(where: fits) ?? xs.count)
        }
    }
}

extension Axis {
    /// The ticks are dates. Before 1970 their values are negative, but their labels are not.
    public var isTime: Bool {
        guard case .number = scale else { return false }
        return role == .dayLabel
    }
    /// False for categories and for numbered lanes that carry names.
    public var isQuantitative: Bool {
        guard case .number = scale else { return false }
        return !hidden && ticks.allSatisfy { tick in
            guard let first = tick.label.first else { return false }
            return tick.value < 0 ? first == "\u{2212}" : first.isNumber
        }
    }
}

/// Shaft and head of an arrow in points. `nil` when nothing remains between the trimmed ends.
public struct ArrowGeometry: Hashable, Sendable {
    public let start: PlanPoint, neck: PlanPoint, tip: PlanPoint, left: PlanPoint, right: PlanPoint

    public init?(from a: PlanPoint, to b: PlanPoint, head: Double, trim: Double) {
        let length = ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
        guard length > 2 * trim + 0.1 else { return nil }
        let ux = (b.x - a.x) / length, uy = (b.y - a.y) / length
        // Short arrows get a smaller head instead of one that points backwards.
        let h = min(head, (length - 2 * trim) * 0.6)
        tip = PlanPoint(b.x - ux * trim, b.y - uy * trim)
        start = PlanPoint(a.x + ux * trim, a.y + uy * trim)
        neck = PlanPoint(tip.x - ux * h, tip.y - uy * h)
        left = PlanPoint(neck.x - uy * h * 0.4, neck.y + ux * h * 0.4)
        right = PlanPoint(neck.x + uy * h * 0.4, neck.y - ux * h * 0.4)
    }
}

/// Pieces of a stack that meet between two pixels would let the background shine through as a thin line.
/// Therefore a piece reaches a little under the piece that is drawn over its edge. What can be seen of it keeps its exact bounds.
public enum StackSeams {
    /// For every bar, in which direction of the value axis its start and its end continue under a later bar: -1, 0 or 1.
    public static func overlaps(_ bars: [Layer.Bar]) -> [(start: Double, end: Double)] {
        let values = bars.flatMap { [$0.start, $0.end] }
        let span = (values.max() ?? 0) - (values.min() ?? 0)
        return bars.indices.map { i in
            let bar = bars[i]
            var out = (start: 0.0, end: 0.0)
            guard bar.paint.opacity == 1, bar.start != bar.end else { return out }
            let direction = bar.end > bar.start ? 1.0 : -1.0
            for cover in bars[(i + 1)...] where cover.category == bar.category && cover.dodge == nil && bar.dodge == nil && cover.width == bar.width {
                // A piece that is thinner than the overlap would not hide it.
                guard cover.paint.opacity == 1, abs(cover.end - cover.start) >= span * 0.02 else { continue }
                if abs(cover.start - bar.end) <= span * 1e-9, (cover.end - cover.start) * direction > 0 { out.end = direction }
                if abs(cover.end - bar.start) <= span * 1e-9, (cover.end - cover.start) * direction > 0 { out.start = -direction }
            }
            return out
        }
    }
}

/// Positions of the redundant keys of filled marks.
public enum KeyPlacement {
    public static func places(_ panel: Panel, _ t: PlotTransform, measure: (String) -> (width: Double, height: Double)) -> [(key: String, center: PlanPoint)] {
        var out: [(key: String, center: PlanPoint)] = []
        // Bars and blocks may cover each other. Their keys move to a part that belongs to one mark alone.
        var boxes: [(key: String, box: PlanRect)] = []
        func addBox(_ key: String?, _ a: PlanPoint?, _ b: PlanPoint?) {
            guard let key, let a, let b else { return }
            boxes.append((key, PlanRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))))
        }
        func add(_ key: String?, _ a: PlanPoint?, _ b: PlanPoint?) {
            guard let key, let a, let b else { return }
            let size = measure(key)
            guard abs(a.x - b.x) >= size.width, abs(a.y - b.y) >= size.height * 0.8 else { return }
            out.append((key, PlanPoint((a.x + b.x) / 2, (a.y + b.y) / 2)))
        }
        for layer in panel.layers {
            switch layer {
            case .bars(let bars, let horizontal):
                var groups: [String] = []
                for bar in bars { if let d = bar.dodge, !groups.contains(d) { groups.append(d) } }
                for bar in bars {
                    let name = PlanValue.category(bar.category)
                    // Subgroups divide the band into equal slots, in order of appearance.
                    let band = horizontal ? t.unit.y : t.unit.x
                    let slot = bar.dodge.flatMap { groups.firstIndex(of: $0) }
                    let offset = slot.map { ((Double($0) + 0.5) / Double(groups.count) - 0.5) * band * 0.8 } ?? 0
                    let half = switch bar.width {
                    case .ratio(let r): band * min(1, r) / 2 / Double(slot == nil ? 1 : groups.count)
                    case .points(let width): width / 2
                    case .inset(let i): band / 2 - i
                    }
                    if horizontal {
                        guard let a = t.point(.number(bar.start), name), let b = t.point(.number(bar.end), name) else { continue }
                        addBox(bar.key, PlanPoint(a.x, a.y + offset - half), PlanPoint(b.x, b.y + offset + half))
                    } else {
                        guard let a = t.point(name, .number(bar.start)), let b = t.point(name, .number(bar.end)) else { continue }
                        addBox(bar.key, PlanPoint(a.x + offset - half, a.y), PlanPoint(b.x + offset + half, b.y))
                    }
                }
            case .blocks(let blocks): for b in blocks { addBox(b.key, t.point(PlanPoint(b.x1, b.y1)), t.point(PlanPoint(b.x2, b.y2))) }
            case .areas(let areas):
                for area in areas {
                    // The tallest sample has the most room.
                    guard let s = area.samples.max(by: { $0.high - $0.low < $1.high - $1.low }) else { continue }
                    guard let a = t.point(PlanPoint(s.x, s.low)), let b = t.point(PlanPoint(s.x, s.high)) else { continue }
                    let x = min(max(a.x, t.frame.x + 8), t.frame.maxX - 8)
                    add(area.key, PlanPoint(x - 8, a.y), PlanPoint(x + 8, b.y))
                }
            case .sectors(let sectors):
                let r = min(t.frame.width, t.frame.height) / 2
                for s in sectors {
                    let d = Geometry.polar((s.start + s.end) * 180, r * (s.inner + s.outer) / 2)
                    let c = PlanPoint(t.frame.x + t.frame.width / 2 + d.x, t.frame.y + t.frame.height / 2 - d.y)
                    let room = min(r * (s.outer - s.inner), r * (s.inner + s.outer) / 2 * (s.end - s.start) * 2 * .pi) / 2
                    add(s.key, PlanPoint(c.x - room, c.y - room), PlanPoint(c.x + room, c.y + room))
                }
            case .points(let points):
                for point in points {
                    // The square inside the circle.
                    guard let p = t.point(point.x, point.y), case let half = point.radius * 0.7 else { continue }
                    add(point.key, PlanPoint(p.x - half, p.y - half), PlanPoint(p.x + half, p.y + half))
                }
            case .shapes(let shapes):
                for shape in shapes where shape.key != nil {
                    let ps = shape.steps.compactMap { step -> PlanPoint? in
                        switch step {
                        case .move(let p), .line(let p), .curve(let p, _, _): t.point(p)
                        case .close: nil
                        }
                    }
                    guard let x0 = ps.map(\.x).min(), let x1 = ps.map(\.x).max(), let y0 = ps.map(\.y).min(), let y1 = ps.map(\.y).max() else { continue }
                    add(shape.key, PlanPoint(x0, y0), PlanPoint(x1, y1))
                }
            default: break
            }
        }
        for (i, own) in boxes.enumerated() {
            let size = measure(own.key), r = own.box
            guard r.width >= size.width, r.height >= size.height * 0.8 else { continue }
            func center(_ across: Double, _ down: Double) -> PlanPoint {
                PlanPoint(r.x + size.width / 2 + across * (r.width - size.width), r.y + r.height / 2 + (down - 0.5) * max(0, r.height - size.height))
            }
            let spots = [(0.5, 0.5), (0.5, 0.1), (0.5, 0.9), (0.1, 0.5), (0.9, 0.5), (0.1, 0.1), (0.9, 0.1), (0.1, 0.9), (0.9, 0.9)].map { center($0.0, $0.1) }
            let free = spots.first { spot in
                let text = PlanRect(x: spot.x - size.width / 2, y: spot.y - size.height / 2, width: size.width, height: size.height)
                return !boxes.enumerated().contains { $0.offset != i && $0.element.box.grown(-0.5).intersects(text) }
            }
            out.append((own.key, free ?? spots[0]))
        }
        return out
    }
}
