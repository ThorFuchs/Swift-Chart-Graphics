// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The shared projections. Several profiles use one family; a profile never owns a renderer.
public enum PlanFamily: String, Codable, Sendable, CaseIterable {
    case categorical, interval, series, grid, statistical, facets, polar, preparedGeometry
}

/// A position on a panel axis. Numbers and categories never mix on one axis.
public enum PlanValue: Hashable, Sendable, Codable {
    case number(Double)
    case category(String)
}

/// What a colour means. Styles turn the role into a concrete colour; the plan holds no colour values.
public indirect enum ColorRole: Hashable, Sendable, Codable {
    case area, label, stroke, background, muted
    /// The theme's "no data" colour.
    case missing
    /// The member that stands for several small ones. It is grey, because it is no category of its own.
    case gathered
    /// Slot in the declared categorical order.
    case categorical(Int)
    /// Position 0...1 on the quantitative scale.
    case sequential(Double)
    /// Position -1...1 on the signed scale; 0 is the neutral centre.
    case diverging(Double)
    /// Label or background colour, whichever has more contrast on the given fill.
    case contrast(on: ColorRole)

    /// The colour stands for a number.
    public var isQuantitative: Bool {
        switch self {
        case .sequential, .diverging: true
        default: false
        }
    }

    /// The colour tells one member from another.
    public var isMember: Bool {
        switch self {
        case .categorical, .gathered: true
        default: false
        }
    }
}

public struct Paint: Hashable, Sendable, Codable {
    public var role: ColorRole
    public var opacity: Double
    public init(_ role: ColorRole, opacity: Double = 1) {
        self.role = role
        self.opacity = opacity
    }
}

public enum PlanSymbol: String, Hashable, Sendable, Codable, CaseIterable {
    case circle, square, triangle, diamond, plus, cross, ring, triangleDown
    /// Order of the non-colour encoding that accompanies categorical colour.
    public static func categorical(_ index: Int) -> PlanSymbol {
        let order: [PlanSymbol] = [.circle, .square, .triangle, .diamond, .plus, .cross, .ring, .triangleDown]
        return order[index % order.count]
    }
}

public struct Stroke: Hashable, Sendable, Codable {
    /// Points. `nil` is the theme's stroke width.
    public var width: Double?
    /// Multiples of the stroke width.
    public var dash: [Double]
    public init(width: Double? = nil, dash: [Double] = []) {
        self.width = width
        self.dash = dash
    }
    public static let theme = Stroke()
    public static let dashed = Stroke(dash: [4, 3])
    public static let hairline = Stroke(width: 0.75)
    public static func categorical(_ index: Int) -> Stroke {
        Stroke(dash: [[], [4, 2], [1, 2], [6, 2, 1, 2], [2, 2], [8, 3], [1, 1], [4, 1, 1, 1]][index % 8])
    }
}

/// Extent of a mark around a category or number.
public enum Extent: Hashable, Sendable, Codable {
    case ratio(Double)
    case points(Double)
    /// The category step minus this many points on each side.
    case inset(Double)
}

public enum TextRole: String, Hashable, Sendable, Codable, CaseIterable {
    case axisLabel, legendLabel, nodeLabel, edgeLabel, dayLabel, mapLabel, swatchCaption, chartTitle
}

public struct PlanPoint: Hashable, Sendable, Codable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { (self.x, self.y) = (x, y) }
}

/// Outline in panel coordinates. Circles and arcs are cubic Bézier curves, so any axis mapping keeps them exact.
public enum PathStep: Hashable, Sendable, Codable {
    case move(PlanPoint)
    case line(PlanPoint)
    case curve(PlanPoint, control1: PlanPoint, control2: PlanPoint)
    case close
}

public enum Layer: Hashable, Sendable, Codable {
    public struct Bar: Hashable, Sendable, Codable {
        public var id: String
        public var category: String
        public var start: Double
        public var end: Double
        public var paint: Paint
        /// Subgroup drawn beside the others instead of over them.
        public var dodge: String?
        public var width: Extent = .ratio(0.7)
        /// Short code drawn when colour alone must not carry the series.
        public var key: String?
        /// `start` is the baseline of a second scale, so it is no value. Zero is one without this.
        public var standsOnStart: Bool?
    }
    /// A rectangle with its centre on the axes.
    public struct Cell: Hashable, Sendable, Codable {
        public var id: String
        public var x: PlanValue
        public var y: PlanValue
        public var width: Extent = .ratio(1)
        public var height: Extent = .ratio(1)
        public var paint: Paint
    }
    /// A rectangle between numeric bounds.
    public struct Block: Hashable, Sendable, Codable {
        public var id: String
        public var x1: Double, x2: Double, y1: Double, y2: Double
        public var paint: Paint
        public var outlined = true
        public var key: String?
    }
    public struct Line: Hashable, Sendable, Codable {
        public var id: String
        /// Drawn in this order. Gaps are separate lines.
        public var points: [PlanPoint]
        public var paint: Paint
        public var stroke: Stroke = .theme
    }
    public struct Area: Hashable, Sendable, Codable {
        public struct Sample: Hashable, Sendable, Codable {
            public var x: Double, low: Double, high: Double
        }
        public var id: String
        public var samples: [Sample]
        public var paint: Paint
        public var key: String?
    }
    public struct Point: Hashable, Sendable, Codable {
        public var id: String
        public var x: PlanValue
        public var y: PlanValue
        /// Points on the page.
        public var radius: Double
        public var symbol: PlanSymbol = .circle
        public var paint: Paint
        public var outlined = false
        /// Short code drawn on a symbol with enough room when colour alone must not carry the group.
        public var key: String?

        public init(id: String, x: PlanValue, y: PlanValue, radius: Double, symbol: PlanSymbol = .circle, paint: Paint, outlined: Bool = false, key: String? = nil) {
            (self.id, self.x, self.y, self.radius) = (id, x, y, radius)
            (self.symbol, self.paint, self.outlined, self.key) = (symbol, paint, outlined, key)
        }
    }
    /// A straight mark parallel to an axis. `from`/`to` nil spans the plot.
    public struct Rule: Hashable, Sendable, Codable {
        public enum Direction: String, Hashable, Sendable, Codable { case horizontal, vertical }
        public var direction: Direction
        public var at: PlanValue
        public var from: Double?
        public var to: Double?
        public var paint: Paint
        public var stroke: Stroke = .theme
    }
    /// Part of a full turn, clockwise from the top. Radii are fractions of the available radius.
    public struct Sector: Hashable, Sendable, Codable {
        public var id: String
        public var start: Double, end: Double
        public var inner: Double, outer: Double
        public var paint: Paint
        public var key: String?
    }
    public struct Label: Hashable, Sendable, Codable {
        public enum Anchor: String, Hashable, Sendable, Codable { case center, above, below, leading, trailing }
        public var text: String
        public var x: PlanValue
        public var y: PlanValue
        public var role: TextRole = .axisLabel
        public var paint = Paint(.label)
        /// Side of the position on which the text sits.
        public var anchor: Anchor = .center
        /// Distance from the position in points.
        public var distance: Double = 0
        /// Panel-space size the text must fit. Text that does not fit is reported and left out of the drawing.
        public var fit: PlanPoint?
        /// Stands on a patch of the background colour, for text that crosses rings, spokes or fills.
        public var backed = false
        /// The size of the text in parts of its role's size. `nil` is 1.
        public var scale: Double?
        /// False when another side would put the text on its own mark. It is then left out and reported.
        public var movable = true

        public init(text: String, x: PlanValue, y: PlanValue, role: TextRole = .axisLabel, paint: Paint = Paint(.label),
                    anchor: Anchor = .center, distance: Double = 0, fit: PlanPoint? = nil, backed: Bool = false, movable: Bool = true) {
            (self.text, self.x, self.y, self.role) = (text, x, y, role)
            (self.paint, self.anchor, self.distance, self.fit) = (paint, anchor, distance, fit)
            (self.backed, self.movable) = (backed, movable)
        }
    }
    public struct Shape: Hashable, Sendable, Codable {
        public var id: String
        public var steps: [PathStep]
        public var fill: Paint?
        public var line: Paint?
        public var stroke: Stroke = .theme
        public var key: String?
    }
    public struct Arrow: Hashable, Sendable, Codable {
        public var id: String
        public var fromX: PlanValue, fromY: PlanValue, toX: PlanValue, toY: PlanValue
        public var paint: Paint
        /// Points on the page.
        public var head: Double
        /// Kept free at both ends, in points, for node symbols.
        public var trim: Double = 0
    }
    public struct Image: Hashable, Sendable, Codable {
        public var id: String
        public var asset: String
        public var x: Double, y: Double
        public var size: Double
    }

    case bars([Bar], horizontal: Bool)
    case cells([Cell])
    case blocks([Block])
    case lines([Line])
    case areas([Area])
    case points([Point])
    case rules([Rule])
    case sectors([Sector])
    case labels([Label])
    case shapes([Shape])
    case arrows([Arrow])
    case images([Image])

    /// Drawn over the Swift Charts marks through the plot's own coordinate transform.
    public var isOverlay: Bool {
        switch self {
        case .labels, .shapes, .arrows, .images: true
        default: false
        }
    }
}

public struct Axis: Hashable, Sendable, Codable {
    public enum Scale: Hashable, Sendable, Codable {
        /// In display order: left to right, top to bottom.
        case category([String])
        case number(lower: Double, upper: Double)
    }
    public var title: String
    public var scale: Scale
    public var ticks: [Tick]
    public var grid: Bool
    public var hidden: Bool
    public var role: TextRole

    public init(_ title: String, _ scale: Scale, ticks: [Tick] = [], grid: Bool = false, hidden: Bool = false, role: TextRole = .axisLabel) {
        self.title = title
        self.scale = scale
        self.ticks = ticks
        self.grid = grid
        self.hidden = hidden
        self.role = role
    }
}

public struct Panel: Hashable, Sendable, Codable {
    public var title: String?
    public var x: Axis
    public var y: Axis
    /// A second scale at the right. Every place, of its ticks and of its marks, is in units of `y`; only its labels are in its own.
    public var trailing: Axis?
    /// One unit has the same length on both axes.
    public var equalUnits: Bool
    public var layers: [Layer]
    /// Arrows between two marks, drawn over everything else.
    public var changes: [Change]?
    /// Lines at a mean or a target across the whole plot.
    public var valueLines: [ValueLine]?
    /// A stretch that the value axis leaves out. All places on it, ticks included, are on the shortened axis.
    public var valueBreak: ValueBreak?
}

public struct LegendEntry: Hashable, Sendable, Codable {
    public enum Swatch: Hashable, Sendable, Codable {
        case fill, line(Stroke), symbol(PlanSymbol)
    }
    public var label: String
    public var paint: Paint
    public var swatch: Swatch
    public var key: String?
}

/// The quantitative key. The scale comes from the data; a style never changes it.
public struct ColorScale: Hashable, Sendable, Codable {
    public enum Kind: String, Hashable, Sendable, Codable { case sequential, diverging }
    public var kind: Kind
    public var title: String
    public var lower: Double
    public var upper: Double
    public var logarithmic: Bool
    public var ticks: [Tick]

    /// Role of a value on this scale.
    public func role(_ value: Double) -> ColorRole {
        switch kind {
        case .diverging:
            let limit = max(abs(lower), abs(upper))
            return .diverging(limit == 0 ? 0 : min(1, max(-1, value / limit)))
        case .sequential:
            let (a, b, v) = logarithmic ? (log(lower), log(upper), log(value)) : (lower, upper, value)
            return .sequential(a == b ? 0.5 : min(1, max(0, (v - a) / (b - a))))
        }
    }
}

/// One observation or summary for selection, keyboard navigation and assistive technology.
public struct ChartItem: Hashable, Sendable, Codable, Identifiable {
    public var id: Int
    public var panel: Int
    public var label: String
    public var value: String
    public var x: PlanValue
    public var y: PlanValue
    /// The text of ``ChartRequest/interaction`` for the pointer.
    public var hint: String?
    /// The names that the data gives this item, where they are not just the label, and the number of its row. A scene makes its IDs of them.
    package var keys: [String]?, row: Int?
    package var names: [String] { keys ?? [label] }
}

/// The accepted input in contract order. It is the table equivalent of the drawing.
public struct ChartTable: Hashable, Sendable, Codable {
    public var columns: [String]
    public var rows: [[String]]
}

public struct PixelFrame: Hashable, Sendable, Codable {
    public var width: Int
    public var height: Int
    /// 96 CSS pixels are 72 points.
    public var pointSize: (width: Double, height: Double) { (Double(width) * 0.75, Double(height) * 0.75) }
}

/// Validated, ordered and unstyled description of one chart. The live view and the static export both draw it.
public struct ChartPlan: Hashable, Sendable, Codable {
    public let selector: String
    public let family: PlanFamily
    /// The contract's `width` and `height` parameters. An export chooses its own physical size.
    public let sourceFrame: PixelFrame
    public let panels: [Panel]
    public let panelColumns: Int
    public let legend: [LegendEntry]
    public let colorScale: ColorScale?
    /// Units, methods and definitions the reader needs next to the drawing.
    public let notes: [String]
    /// What the drawing shows, where neither an axis nor the legend says it. A finish without notes writes it above the plot.
    public let subject: String?
    public let diagnostics: [ChartDiagnostic]
    public let items: [ChartItem]
    public private(set) var table: ChartTable
    /// One paragraph for assistive technology.
    public let summary: String
    /// How the numbers in the texts of this plan are written.
    public let numberFormat: ChartNumberFormat
    /// The numbers as a table that shares the places of the marks, where the request asks for one.
    public private(set) var dataTable: DataTable?
    /// The entries behind the member that stands for several small ones, where the request asks for them below the drawing.
    public private(set) var othersNote: OthersNote?

    /// Validates the request against its contract and its semantic rules.
    public init(_ request: ChartRequest, format: ChartNumberFormat = .posix) throws {
        self = try Planner.plan(request, format: format)
    }

    init(selector: String, family: PlanFamily, sourceFrame: PixelFrame, panels: [Panel], panelColumns: Int,
         legend: [LegendEntry], colorScale: ColorScale?, notes: [String], subject: String? = nil, diagnostics: [ChartDiagnostic],
         items: [ChartItem], table: ChartTable, summary: String, numberFormat: ChartNumberFormat) {
        self.selector = selector
        self.family = family
        self.sourceFrame = sourceFrame
        self.panels = panels
        self.panelColumns = panelColumns
        self.legend = legend
        self.colorScale = colorScale
        self.notes = notes
        self.subject = subject
        self.diagnostics = diagnostics
        self.items = items
        self.table = table
        self.summary = summary
        self.numberFormat = numberFormat
    }

    /// Further columns also belong to the table for assistive technology.
    mutating func add(_ dataTable: DataTable?, from request: JSONValue) {
        self.dataTable = dataTable
        guard dataTable != nil else { return }
        for column in request["columns"]?.arrayValue ?? [] {
            table.columns.append(column["name"]?.stringValue ?? "")
            for (i, value) in (column["values"]?.arrayValue ?? []).enumerated() where table.rows.indices.contains(i) {
                table.rows[i].append(value.stringValue ?? value.numberValue.map(numberFormat.exact) ?? "")
            }
        }
    }

    mutating func add(_ note: OthersNote?) { othersNote = note }

    /// Stable text form for debugging, comparison and cache keys.
    public func debugJSON(pretty: Bool = true) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty ? [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(self), as: UTF8.self)
    }

    /// Every colour role in the plan, for resolving a palette before anything is drawn.
    public var colorRoles: Set<ColorRole> {
        var roles: Set<ColorRole> = []
        func add(_ paint: Paint?) {
            guard let role = paint?.role else { return }
            roles.insert(role)
            if case .contrast(let fill) = role { roles.insert(fill) }
        }
        for entry in legend { add(entry.paint) }
        if panels.contains(where: { $0.changes != nil || $0.valueLines != nil || $0.valueBreak != nil }) { roles.formUnion([.label, .background]) }
        // A cut piece of a stack has its number inside, in every finish.
        for panel in panels where panel.valueBreak != nil {
            for case .bars(let bars, _) in panel.layers { bars.forEach { roles.insert(.contrast(on: $0.paint.role)) } }
        }
        if othersNote != nil { roles.insert(.muted) }
        if dataTable != nil { roles.formUnion([.label, .muted, .stroke, .background]) }
        for layer in panels.flatMap(\.layers) {
            switch layer {
            case .bars(let items, _): items.forEach { add($0.paint) }
            case .cells(let items): items.forEach { add($0.paint) }
            case .blocks(let items): items.forEach { add($0.paint) }
            case .lines(let items): items.forEach { add($0.paint) }
            case .areas(let items): items.forEach { add($0.paint) }
            case .points(let items): items.forEach { add($0.paint) }
            case .rules(let items): items.forEach { add($0.paint) }
            case .sectors(let items): items.forEach { add($0.paint) }
            case .labels(let items): items.forEach { add($0.paint) }
            case .shapes(let items): items.forEach { add($0.fill); add($0.line) }
            case .arrows(let items): items.forEach { add($0.paint) }
            case .images: break
            }
        }
        return roles
    }

    /// Slots needed from the categorical palette.
    public var categoricalCount: Int {
        colorRoles.compactMap { if case .categorical(let i) = $0 { i + 1 } else { nil } }.max() ?? 0
    }

    /// Asset identifiers the host has to supply.
    public var assets: Set<String> {
        Set(panels.flatMap(\.layers).flatMap { layer -> [String] in
            if case .images(let images) = layer { images.map(\.asset) } else { [] }
        })
    }
}
