// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import DiagramKit
import enum Paint.TilePrimitive

/// Every colour of a chart in the terms of the scene, resolved before anything is drawn.
struct ChartColors {
    private var colors: [ColorRole: ChartRGB], starts: [ColorRole: ChartRGB] = [:], fills: [ColorRole: ResolvedFill] = [:]
    private(set) var tiles: [String: SceneTile] = [:]
    private var tileNames: [ColorRole: String] = [:]

    init(_ plan: ChartPlan, theme: ChartTheme, finish: ChartFinish) throws {
        colors = try theme.palette(for: plan)
        if finish.refinesMarks { colors[.muted] = try theme.color(.muted) }
        for role in Array(colors.keys) {
            if finish.valueLabels != .never, role.isMember { colors[.contrast(on: role)] = try theme.color(.contrast(on: role)) }
            starts[role] = try theme.gradientStart(role)
            fills[role] = try theme.fill(role)
        }
        for case .contrast(let fill) in Array(colors.keys) where finish.fillText == .white { colors[.contrast(on: fill)] = try theme.white(on: fill) }
        for (i, item) in fills.sorted(by: { "\($0.key)" < "\($1.key)" }).enumerated() {
            guard case .tile(let tile) = item.value else { continue }
            tileNames[item.key] = "pattern\(i + 1)"
            tiles["pattern\(i + 1)"] = Self.tile(tile)
        }
    }

    func color(_ role: ColorRole, opacity: Double = 1) -> DiagramColor {
        guard let color = colors[role] else { preconditionFailure("init resolves every role") }
        return .init(color, opacity: opacity)
    }

    /// The fill of a mark. A gradient spans `box`. A swatch is flat unless the host chose a gradient or a pattern.
    func fill(_ paint: Paint, box: PlanRect, isFlat: Bool = false) -> ScenePaint {
        func linear(_ stops: [ChartFill.Stop], _ start: PlanPoint, _ end: PlanPoint) -> ScenePaint {
            func point(_ p: PlanPoint) -> ScenePoint { .init(x: box.x + p.x * box.width, y: box.y + p.y * box.height) }
            return .linear(from: point(start), to: point(end), stops: ChartSVG.perceptual(stops).map { .init(offset: $0.offset, color: .init($0.color, opacity: paint.opacity)) })
        }
        switch fills[paint.role] {
        case .gradient(let stops, let start, let end)?: return linear(stops, start, end)
        // A pattern has no opacity of its own; the plan asks for one only where marks cover each other.
        case .tile?: if let name = tileNames[paint.role] { return .pattern(name) }
        case nil: break
        }
        guard !isFlat, let top = starts[paint.role], let color = colors[paint.role] else { return .color(color(paint.role, opacity: paint.opacity)) }
        return linear([.init(offset: 0, color: top), .init(offset: 1, color: color)], PlanPoint(0, 0), PlanPoint(0, 1))
    }

    /// The plate under a text on a pattern, in the background colour of the pattern.
    func plate(_ role: ColorRole) -> DiagramColor? {
        guard case .contrast(let fill) = role, case .tile(let tile)? = fills[fill] else { return nil }
        return .init(tile.background)
    }

    private static func tile(_ tile: ChartTile) -> SceneTile {
        let (width, height) = (tile.width, tile.height)
        var shapes = [SceneShape(.rect(.init(x: 0, y: 0, width: width, height: height)), fill: .color(.init(tile.background)))]
        for shape in tile.shapes {
            // What crosses an edge goes on at the opposite one.
            for column in -1...1 {
                for row in -1...1 {
                    func point(_ x: Double, _ y: Double) -> ScenePoint { .init(x: (x + Double(column)) * width, y: (y + Double(row)) * height) }
                    func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> SceneRect { .init(x: point(x, y).x, y: point(x, y).y, width: w * width, height: h * height) }
                    let outline: SceneOutline = switch shape.outline {
                    case .rectangle(let x, let y, let w, let h): .rect(box(x, y, w, h))
                    case .circle(let x, let y, let r): .ellipse(box(x - r, y - r, 2 * r, 2 * r))
                    case .polygon(let v): .path(stride(from: 0, to: v.count - 1, by: 2).map { $0 == 0 ? .move(point(v[0], v[1])) : .line(point(v[$0], v[$0 + 1])) } + [.close])
                    }
                    var drawn = SceneShape(outline, fill: .color(.init(shape.color)))
                    drawn.isEvenOdd = true
                    shapes.append(drawn)
                }
            }
        }
        return .init(size: .init(width: width, height: height), shapes: shapes)
    }
}

extension DiagramColor {
    init(_ color: ChartRGB, opacity: Double = 1) {
        func byte(_ value: Double) -> UInt8 { UInt8((min(max(value, 0), 1) * 255).rounded()) }
        self.init(red: byte(color.red), green: byte(color.green), blue: byte(color.blue), alpha: byte(color.alpha * opacity))
    }
}
