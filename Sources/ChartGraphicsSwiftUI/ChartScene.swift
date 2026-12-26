// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import CoreGraphics
import CryptoKit
import DesignTokensCore
import Foundation
import SwiftUI
import enum Paint.TilePrimitive

public struct ChartOptions: Hashable, Sendable, Codable {
    /// Letters or signs inside filled marks. `nil` follows "Differentiate Without Color".
    public var redundancyKeys: Bool?
    /// Units, methods and definitions under the drawing. Off unless asked for, except with ``ChartFinish/plain``.
    /// They are always in ``ChartPlan/notes`` for the document around the drawing.
    public var showsNotes: Bool
    /// Written over the drawing. `nil` leaves the title to the document around it.
    public var title: String?
    /// ``ChartFinish/plain`` draws the plan as it is, with every axis, legend and note.
    public var finish: ChartFinish
    public init(redundancyKeys: Bool? = nil, showsNotes: Bool? = nil, title: String? = nil, finish: ChartFinish = .refined) {
        self.redundancyKeys = redundancyKeys
        self.showsNotes = showsNotes ?? (finish == .plain)
        self.title = title
        self.finish = finish
    }
}

/// What the last layout did with positions and text. Read it after rendering.
@MainActor
public final class ChartLayoutLog {
    public struct PanelReport: Sendable {
        /// The plot in the panel's own coordinates.
        public var plotFrame: PlanRect
        /// The same rectangle in the coordinates of the whole drawing.
        public var pageFrame: PlanRect
        /// Largest distance in points between Swift Charts' own positions and the shared transform.
        public var deviation: Double
        /// Direct labels left out because they had no free or large enough place.
        public var omittedLabels: [String]
        public var axisLabels: AxisLabelLayout
        /// Names beside the plot that may end in an ellipsis, because two lines do not hold them.
        public var shortenedNames: [String] = []
    }
    public internal(set) var panels: [Int: PanelReport] = [:]
    /// The size in points from which on the drawing has room for its data table, when this one has not. The drawing then has no table.
    public internal(set) var sizeForTable: CGSize?
    public init() {}
}

/// The corners and gaps of a style in points.
struct MarkShape {
    let radius: Double, gap: Double

    init?(_ shape: DiagramShape) {
        guard shape != .plain else { return nil }
        (radius, gap) = (shape.markRadius * 72 / 96, shape.markGap * 72 / 96)
    }
    /// Cells and blocks lie close together and get half of the radius. A small mark gets less.
    func corner(_ width: Double, _ height: Double, tiled: Bool = false) -> Double {
        max(0, min(tiled ? radius / 2 : radius, width / 2, height / 2))
    }
}

/// A plan with every colour, face and asset resolved. Drawing it cannot fail.
@MainActor
public struct ChartScene {
    public let plan: ChartPlan
    public let appearance: ChartAppearance
    public let options: ChartOptions
    public let log = ChartLayoutLog()
    let assets: [String: CGImage]
    private let colors: [ColorRole: SwiftUI.Color]
    /// The colours as text on the background.
    private let names: [ColorRole: SwiftUI.Color]
    private let lifted: [ColorRole: SwiftUI.Color]
    /// Gradients and patterns of a host.
    private let fills: [ColorRole: ResolvedFill]

    /// Images come from the host under their identifier. Nothing is loaded from a path or the network.
    public init(plan: ChartPlan, appearance: ChartAppearance, options: ChartOptions = .init(), assets: [String: CGImage] = [:]) throws {
        if let name = plan.assets.sorted().first(where: { assets[$0] == nil }) { throw ChartThemeError.missingAsset(name) }
        self.plan = plan
        self.appearance = appearance
        self.options = options
        self.assets = assets.filter { plan.assets.contains($0.key) }
        var palette = try appearance.theme.palette(for: plan)
        if options.finish.refinesMarks { palette[.muted] = try appearance.theme.color(.muted) }
        if options.finish.valueLabels != .never {
            // Shares stand inside their pieces.
            for role in Array(palette.keys) { if case .categorical = role { palette[.contrast(on: role)] = try appearance.theme.color(.contrast(on: role)) } }
        }
        if options.finish.fillText == .white {
            for case .contrast(let fill) in Array(palette.keys) { palette[.contrast(on: fill)] = try appearance.theme.white(on: fill) }
        }
        self.names = options.finish.seriesNames == .never ? [:] : palette.mapValues { SwiftUI.Color(chartRGB: appearance.theme.readable($0)) }
        self.colors = palette.mapValues { SwiftUI.Color(chartRGB: $0) }
        var lifted: [ColorRole: SwiftUI.Color] = [:]
        for role in palette.keys { lifted[role] = try appearance.theme.gradientStart(role).map { SwiftUI.Color(chartRGB: $0) } }
        self.lifted = lifted
        var fills: [ColorRole: ResolvedFill] = [:]
        for role in palette.keys { fills[role] = try appearance.theme.fill(role) }
        self.fills = fills
    }

    func color(_ role: ColorRole) -> SwiftUI.Color {
        guard let color = colors[role] else { preconditionFailure("init resolves every role") }
        return color
    }
    func color(_ paint: Paint) -> SwiftUI.Color {
        let base = color(paint.role)
        return paint.opacity == 1 ? base : base.opacity(paint.opacity)
    }
    /// Values have their own colours, names of curves among them that of their curve.
    func endColor(_ role: ColorRole) -> SwiftUI.Color { if case .categorical = role { nameColor(role) } else { color(role) } }
    func nameColor(_ role: ColorRole) -> SwiftUI.Color { names[role] ?? color(.label) }
    func measure(_ text: String, _ role: TextRole) -> (width: Double, height: Double) {
        let face = appearance.face(role), lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { face.size(String($0)) }
        return (lines.map(\.width).max() ?? 0, face.lineHeight * Double(max(1, lines.count)))
    }
    /// The fill of a mark, a shape or an area.
    func fill(_ paint: Paint) -> AnyShapeStyle {
        switch fills[paint.role] {
        case .gradient(let stops, let start, let end)?:
            let colors = stops.map { Gradient.Stop(color: SwiftUI.Color(chartRGB: $0.color), location: $0.offset) }
            return blend(LinearGradient(stops: colors, startPoint: UnitPoint(x: start.x, y: start.y), endPoint: UnitPoint(x: end.x, y: end.y)), paint.opacity)
        case .tile(let tile)?:
            return AnyShapeStyle(ImagePaint(image: tile.image(opacity: paint.opacity)))
        case nil: break
        }
        guard let top = lifted[paint.role] else { return AnyShapeStyle(color(paint)) }
        return blend(LinearGradient(colors: [top, color(paint.role)], startPoint: .top, endPoint: .bottom), paint.opacity)
    }
    /// The opacity belongs to the whole gradient. A PDF drops the opacity of its colours.
    private func blend(_ gradient: LinearGradient, _ opacity: Double) -> AnyShapeStyle {
        opacity == 1 ? AnyShapeStyle(gradient) : AnyShapeStyle(gradient.opacity(opacity))
    }
    /// The swatch of a legend shows a gradient or a pattern of the host, otherwise the colour alone.
    func swatch(_ paint: Paint) -> AnyShapeStyle { fills[paint.role] == nil ? AnyShapeStyle(color(paint)) : fill(paint) }
    /// The plate under a text on a pattern, in the background colour of the pattern.
    func plate(_ paint: Paint) -> SwiftUI.Color? {
        guard case .contrast(let fill) = paint.role, case .tile(let tile)? = fills[fill] else { return nil }
        return SwiftUI.Color(chartRGB: tile.background)
    }
    /// Corners and gaps in points, or `nil` for a plain style.
    var marks: MarkShape? { MarkShape(appearance.theme.shape) }
    /// DesignTokensCore has a `StrokeStyle` of its own.
    func style(_ stroke: ChartGraphicsCore.Stroke) -> SwiftUI.StrokeStyle {
        let width = stroke.width ?? appearance.theme.strokeWidthPoints
        return SwiftUI.StrokeStyle(lineWidth: width, lineCap: .butt, lineJoin: .round, dash: stroke.dash.map { CGFloat($0 * max(1, width)) })
    }

    /// Changes whenever anything that affects the drawing changes, and only then.
    public func renderKey(size: CGSize, output: String) throws -> String {
        var images: [String] = []
        for (name, image) in assets.sorted(by: { $0.key < $1.key }) {
            let bytes = image.dataProvider?.data as Data? ?? Data()
            images.append("\(name)=\(image.width)x\(image.height):\(Self.hex(bytes))")
        }
        let palette = colors.keys.compactMap { role in
            (try? appearance.theme.color(role)).map { "\(role)=\($0.red),\($0.green),\($0.blue),\($0.alpha)" }
        }.sorted()
        let shape = appearance.theme.shape == .plain ? [] : ["\(appearance.theme.shape)"]
        let faces = appearance.runs.map { "\($0.role)=\($0.face.sha256)#\($0.face.faceIndex)\($0.face.variation.map { "/\($0.tag)=\($0.value)" }.joined())@\($0.sizePoints)/\($0.letterSpacingPoints)/\($0.lineHeightPoints)" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let parts: [String] = [
            // The plan carries selector, data, context, parameters and number locale.
            try plan.debugJSON(pretty: false), String(decoding: try encoder.encode(options), as: UTF8.self),
            "\(Double(size.width))x\(Double(size.height))", output, appearance.theme.profile.rawValue, appearance.theme.context.rawValue,
            ChartTheme.styleRevision, appearance.theme.scaleIdentity, Self.rendererVersion,
        ] + palette + shape + appearance.theme.fillIdentity + faces + images
        return Self.hex(Data(parts.joined(separator: "\u{1F}").utf8))
    }

    /// Increase with every intended change of the drawing.
    public static let rendererVersion = "5"

    private static func hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

extension ChartTile {
    /// One tile as a drawing, not as pixels. Shapes that cross an edge go on at the opposite one.
    func image(opacity: Double) -> Image {
        Image(size: CGSize(width: width, height: height), opaque: opacity == 1, colorMode: .nonLinear) { context in
            context.opacity = opacity
            // One layer, or shapes that lie over each other would show through.
            context.drawLayer { layer in
                layer.fill(Path(CGRect(x: 0, y: 0, width: width, height: height)), with: .color(SwiftUI.Color(chartRGB: background)))
                for shape in shapes {
                    for x in -1...1 {
                        for y in -1...1 {
                            layer.fill(shape.outline.path(width, height, x, y), with: .color(SwiftUI.Color(chartRGB: shape.color)), style: FillStyle(eoFill: true))
                        }
                    }
                }
            }
        }
    }
}

extension TilePrimitive {
    fileprivate func path(_ width: Double, _ height: Double, _ column: Int, _ row: Int) -> Path {
        func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: (x + Double(column)) * width, y: (y + Double(row)) * height) }
        switch self {
        case .rectangle(let x, let y, let w, let h):
            return Path(CGRect(origin: point(x, y), size: CGSize(width: w * width, height: h * height)))
        case .circle(let x, let y, let radius):
            return Path(ellipseIn: CGRect(origin: point(x - radius, y - radius), size: CGSize(width: 2 * radius * width, height: 2 * radius * height)))
        case .polygon(let values):
            return Path { path in
                path.addLines(stride(from: 0, to: values.count - 1, by: 2).map { point(values[$0], values[$0 + 1]) })
                path.closeSubpath()
            }
        }
    }
}
