// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The entries behind a member that stands for several small ones, for a note below the drawing.
public struct OthersNote: Hashable, Sendable, Codable {
    public struct Entry: Hashable, Sendable, Codable {
        public var name: String
        public var value: Double
    }
    public var label: String
    /// The largest first.
    public var entries: [Entry]
    /// The words for entries that have no room. `{count}` is their number.
    public var more: String
    var format: ChartNumberFormat

    public static let lineLimit = 3

    /// Every entry with its number, or as many as `lines` lines of this width hold, and then how many more there are with their sum.
    /// A name stays together with its number.
    public func text(width: Double, lines: Int = lineLimit, measure: (String) -> Double) -> String {
        func broken(_ count: Int) -> (text: String, whole: Bool) {
            TextLines.broken(text(first: count), width: width, most: lines, splitsWords: false, measure: measure)
        }
        // A name of its own that is wider than the drawing may break.
        func fits(_ count: Int) -> Bool {
            let (text, whole) = broken(count)
            return whole && text.split(separator: "\n").allSatisfy { measure(String($0)) <= width }
        }
        if fits(entries.count) { return broken(entries.count).text }
        var (low, high) = (0, entries.count)
        while low + 1 < high {
            let middle = (low + high) / 2
            if fits(middle) { low = middle } else { high = middle }
        }
        return fits(low) ? broken(low).text : TextLines.broken(text(first: low).replacing("\u{A0}", with: " "), width: width, most: lines, measure: measure).text
    }

    /// The first entries with their numbers, and the sum of all others.
    public func text(first count: Int) -> String {
        var parts = entries.prefix(count).map { "\($0.name) \(format.string($0.value))" }
        let rest = entries.dropFirst(count)
        if !rest.isEmpty {
            parts.append("\(more.replacing("{count}", with: "\(rest.count)")) (\(format.string(rest.reduce(0) { $0 + $1.value })))")
        }
        return "\(label): " + parts.map { $0.replacing(" ", with: "\u{A0}") }.joined(separator: ", ")
    }
}

/// Reads `others` of a request: which member stands for several small ones.
struct Others: Hashable, Sendable {
    /// How a profile draws the members of a role.
    private enum Look {
        /// Each has its colour.
        case color
        /// Each has its place, and all have one colour.
        case place
        /// Each has its place, and the colours tell something else.
        case plain
    }

    private static let looks: [String: [String: Look]] = [
        "keyed-measures/composition/radial-part-to-whole": ["category": .color],
        "keyed-measures/unit/waffle-composition": ["component": .color],
        "keyed-measures/seat-layout/semicircular-seat-map": ["group": .color],
        "keyed-measures/bar/vertical-category-column": ["category": .place],
        "keyed-measures/bar/horizontal-ranked-bar": ["category": .place],
        "keyed-measures/bar/pareto-column": ["category": .place],
        "keyed-measures/dot/lollipop-comparison": ["category": .place],
        "keyed-measures/dot/category-dot": ["category": .place],
        "keyed-measures/unit/isotype-unit": ["category": .place],
        "keyed-measures/bar/stacked-absolute-column": ["segment": .color, "category": .plain],
        "keyed-measures/bar/stacked-proportion-column": ["segment": .color, "category": .plain],
        "keyed-measures/bar/grouped-column": ["segment": .color, "category": .plain],
        "keyed-measures/bar/horizontal-stacked-composition": ["component": .color, "category": .plain],
        "keyed-measures/bar/horizontal-stacked-proportion": ["component": .color, "category": .plain],
        "keyed-measures/marimekko/marimekko": ["component": .color, "group": .plain],
        "keyed-measures/composition/concentric-ring-composition": ["category": .color, "ring": .plain],
        "keyed-measures/bar/faceted-category-column": ["category": .place, "panel": .plain],
        "indexed-series/area/stacked-absolute-area": ["series": .color],
        "indexed-series/area/stacked-proportion-area": ["series": .color],
        "indexed-series/area/streamgraph": ["series": .color],
        "sample-populations/histogram/stacked-frequency-histogram": ["component": .color],
    ]

    let role: String
    let label: String
    let note: OthersNote?
    private let look: Look
    /// Its slot in the palette. A profile that arranges its rows may leave out members without a share.
    private let slot: Int?

    init(_ value: JSONValue, _ input: Input) throws {
        guard let looks = Self.looks[input.selector] else {
            throw ChartIssue(.unsupported, "'\(input.selector)' has no members that one can stand for", path: "/others")
        }
        guard let members = value.objectValue else { throw ChartIssue(.schema, "expected an object", path: "/others") }
        if let extra = members.keys.sorted().first(where: { !["role", "label", "entries", "note"].contains($0) }) {
            throw ChartIssue(.schema, "unknown field '\(extra)'", path: "/others/\(extra)")
        }
        guard let role = members["role"]?.stringValue, let label = members["label"]?.stringValue, !label.isEmpty else {
            throw ChartIssue(.schema, "a role and a label are required", path: "/others")
        }
        guard let look = looks[role] else {
            throw ChartIssue(.unsupported, "'\(role)' is not one of \(looks.keys.sorted().joined(separator: ", "))", path: "/others/role")
        }
        let names = try input.supplied.map { try $0.text(role) }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        guard names.contains(label) else { throw ChartIssue(.membership, "'\(label)' has no row", path: "/others/label", identity: label) }
        // Only the order of the caller decides about places and colours, so it has to be right.
        guard names.last == label, input.context["\(role)Order"]?.arrayValue.map({ $0.last?.stringValue == label }) ?? true else {
            throw ChartIssue(.order, "'\(label)' stands for several others and comes after them", path: "/others/label", identity: label)
        }
        (self.role, self.label, self.look, slot) = (role, label, look, try input.context["\(role)Order"] == nil ? input.names(role).firstIndex(of: label) : names.count - 1)
        note = try Self.note(members, label, input.format)
    }

    private static func note(_ members: [String: JSONValue], _ label: String, _ format: ChartNumberFormat) throws -> OthersNote? {
        guard let list = (members["entries"] ?? []).arrayValue else { throw ChartIssue(.schema, "expected a list", path: "/others/entries") }
        let entries = try list.enumerated().map { i, entry -> OthersNote.Entry in
            guard let own = entry.objectValue, Set(own.keys) == ["name", "value"], let name = own["name"]?.stringValue, !name.isEmpty, let value = own["value"]?.numberValue, value.isFinite else {
                throw ChartIssue(.schema, "an entry has a name and a number", path: "/others/entries/\(i)")
            }
            return .init(name: name, value: value)
        }
        var more = "and {count} more"
        switch members["note"] {
        case nil, .bool(false): return nil
        case .bool(true): break
        case .object(let words):
            guard Set(words.keys) == ["more"], let text = words["more"]?.stringValue, text.contains("{count}") else {
                throw ChartIssue(.schema, "'more' is a text with {count}", path: "/others/note")
            }
            more = text
        default: throw ChartIssue(.schema, "expected true, false or an object", path: "/others/note")
        }
        guard !entries.isEmpty else { return nil }
        // Of equal numbers the earlier entry comes first.
        let sorted = entries.enumerated().sorted { ($1.element.value, $0.offset) < ($0.element.value, $1.offset) }.map(\.element)
        return OthersNote(label: label, entries: sorted, more: more, format: format)
    }

    // MARK: Grey

    /// The plan with this member in grey, which takes no colour from the palette.
    func drawn(in plan: ChartPlan) -> ChartPlan {
        func recolored(_ role: ColorRole) -> ColorRole {
            switch role {
            case .categorical(let own) where look == .color && own == slot: .gathered
            case .contrast(let fill): .contrast(on: recolored(fill))
            default: role
            }
        }
        func quiet(_ paint: Paint) -> Paint { Paint(recolored(paint.role), opacity: paint.opacity) }
        func quiet(_ paint: Paint, at places: PlanValue...) -> Paint {
            look == .place && places.contains(.category(label)) ? Paint(.gathered, opacity: paint.opacity) : quiet(paint)
        }
        // Symbols of a row stand in a lane with its name.
        func isLane(_ value: PlanValue, _ axis: Axis) -> Bool {
            guard look == .place, case .number(let place) = value else { return false }
            return axis.ticks.contains { $0.value == place && $0.label == label }
        }
        let panels = plan.panels.map { panel in
            var panel = panel
            panel.layers = panel.layers.map { layer in
                switch layer {
                case .bars(let bars, let horizontal): .bars(bars.map { var bar = $0; bar.paint = quiet(bar.paint, at: .category(bar.category)); return bar }, horizontal: horizontal)
                case .points(let points): .points(points.map { point in
                    var point = point
                    // The curve over the columns of a Pareto chart belongs to all of them.
                    if plan.selector != "keyed-measures/bar/pareto-column" { point.paint = quiet(point.paint, at: point.x, point.y) }
                    if isLane(point.y, panel.y) { point.paint.role = .gathered }
                    return point
                })
                case .rules(let rules): .rules(rules.map { rule in
                    var rule = rule
                    if rule.from != nil { rule.paint = quiet(rule.paint, at: rule.at) }
                    return rule
                })
                case .blocks(let blocks): .blocks(blocks.map { var block = $0; block.paint = quiet(block.paint); return block })
                case .sectors(let sectors): .sectors(sectors.map { var sector = $0; sector.paint = quiet(sector.paint); return sector })
                case .areas(let areas): .areas(areas.map { var area = $0; area.paint = quiet(area.paint); return area })
                case .lines(let lines): .lines(lines.map { var line = $0; line.paint = quiet(line.paint); return line })
                case .labels(let labels): .labels(labels.map { var label = $0; label.paint = quiet(label.paint); return label })
                case .shapes(let shapes): .shapes(shapes.map { var shape = $0; (shape.fill, shape.line) = (shape.fill.map { quiet($0) }, shape.line.map { quiet($0) }); return shape })
                case .cells, .arrows, .images: layer
                }
            }
            return panel
        }
        let legend = plan.legend.map { var entry = $0; entry.paint = quiet(entry.paint); return entry }
        var summary = plan.summary
        // More entries than this are no help to a listener. The document has all of them.
        if let note { summary += " \(note.text(first: note.entries.count > 20 ? 19 : note.entries.count).replacing("\u{A0}", with: " "))." }
        return ChartPlan(selector: plan.selector, family: plan.family, sourceFrame: plan.sourceFrame, panels: panels, panelColumns: plan.panelColumns, legend: legend, colorScale: plan.colorScale,
                         notes: plan.notes, subject: plan.subject, diagnostics: plan.diagnostics, items: plan.items, table: plan.table, summary: summary, numberFormat: plan.numberFormat)
    }
}
