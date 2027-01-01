// SPDX-License-Identifier: Apache-2.0
import Foundation

/// One schema-checked input row that remembers where it came from.
struct Row {
    let index: Int
    var values: [String: JSONValue]

    func text(_ field: String) throws -> String {
        guard let value = values[field]?.stringValue else { throw issue(.schema, "expected text", field) }
        return value
    }
    func number(_ field: String) throws -> Double {
        guard let value = values[field]?.numberValue else { throw issue(.schema, "expected a number", field) }
        return value
    }
    func optional(_ field: String) -> Double? { values[field]?.numberValue }

    /// A whole number, also where a local draft's schema only says `number`.
    func integer(_ field: String) throws -> Int {
        let value = try number(field)
        guard value == value.rounded(), abs(value) <= 1e9 else { throw issue(.range, "expected a whole number", field) }
        return Int(value)
    }

    /// The text fields, or else the first field: how the caller would recognise the row.
    var identity: String {
        let texts = values.keys.sorted().compactMap { values[$0]?.stringValue }
        return texts.isEmpty ? "row \(index)" : texts.joined(separator: " · ")
    }

    func issue(_ code: ChartIssue.Code, _ message: String, _ field: String? = nil) -> ChartIssue {
        ChartIssue(code, message, path: "/data/\(index)" + (field.map { "/\($0)" } ?? ""), row: index, identity: identity)
    }
}

/// Schema-checked request with the defaults of its parameters filled in.
struct Input {
    static let rowLimit = 10_000

    let selector: String
    let contract: ChartContract
    /// The rows as supplied, for the table, and their fields in the order of the schema.
    let supplied: [Row]
    let fields: [String]
    /// What the planner reads. For some profiles `CatalogueInput` derives these rows from the supplied ones.
    var rows: [Row]
    var context: [String: JSONValue]
    let parameters: [String: JSONValue]
    let format: ChartNumberFormat
    /// Whether the request follows the contract of today, not the format before it.
    let isCurrent: Bool
    /// The member that stands for several small ones.
    private(set) var others: Others?
    /// Texts for the pointer by the number of the row.
    private(set) var hints: [Int: String] = [:]
    /// What the plan reports besides the diagnostics of its planner.
    var notices: [ChartDiagnostic] = []

    init(_ request: ChartRequest, format: ChartNumberFormat) throws {
        contract = try ChartContract.contract(for: request.selector)
        if let count = request.data.arrayValue?.count, count > Self.rowLimit {
            throw ChartIssue(.limit, "\(count) rows exceed the limit of \(Self.rowLimit)", path: "/data")
        }
        let (schemas, isEarlier) = try InputSchemas.matching(request, contract)
        selector = request.selector
        supplied = (request.data.arrayValue ?? []).enumerated().map { Row(index: $0, values: $1.objectValue ?? [:]) }
        fields = schemas.fields
        rows = supplied
        context = request.context.objectValue ?? [:]
        var parameters = request.parameters.objectValue ?? [:]
        for (name, schema) in schemas.parameterSchema["properties"]?.objectValue ?? [:] where parameters[name] == nil {
            parameters[name] = schema["default"]
        }
        self.parameters = parameters
        self.format = format
        isCurrent = !isEarlier
        guard isCurrent else {
            if request.interaction != nil { throw ChartIssue(.unsupported, "the input format before the catalogue has no texts for the pointer", path: "/interaction") }
            if request.others != nil { throw ChartIssue(.unsupported, "the input format before the catalogue has no gathered member", path: "/others") }
            return
        }
        for (key, value) in CatalogueInput.constants[selector] ?? [:] { context[key] = .string(value) }
        try CatalogueInput.translations[selector]?(&self)
        others = try request.others.map { try Others($0, self) }
        hints = try request.interaction.map { try Hints.read($0, self) } ?? [:]
    }

    // MARK: Context and parameters

    func text(_ key: String) throws -> String {
        guard let value = context[key]?.stringValue else { throw declaration(key, "expected text") }
        return value
    }
    func number(_ key: String) throws -> Double {
        guard let value = context[key]?.numberValue else { throw declaration(key, "expected a number") }
        return value
    }
    func list(_ key: String) throws -> [String] {
        guard let value = context[key]?.arrayValue else { throw declaration(key, "expected a list") }
        let names = value.compactMap(\.stringValue)
        guard Set(names).count == names.count else { throw declaration(key, "names must be unique") }
        return names
    }
    /// The name of an axis, which some contracts leave out.
    func title(_ key: String) -> String { context[key]?.stringValue ?? "" }

    /// A number that the earlier formats carry as text, such as a threshold.
    func declaredNumber(_ key: String) throws -> Double {
        if let value = context[key]?.numberValue { return value }
        let raw = try text(key).trimmingCharacters(in: .whitespaces)
        guard let value = Double(raw), value.isFinite else { throw declaration(key, "'\(raw)' is not a number") }
        return value
    }
    /// An order that the earlier formats carry as text: `A,B,C` or `0: speed; 1: quality`.
    func declaredList(_ key: String) throws -> [String] {
        if context[key]?.arrayValue != nil { return try list(key) }
        let raw = try text(key)
        let numbered = raw.contains(";")
        let parts = raw.split(separator: numbered ? ";" : ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let names = try parts.enumerated().map { i, part -> String in
            guard numbered, let colon = part.firstIndex(of: ":") else { return part }
            guard Int(part[..<colon]) == i else { throw declaration(key, "'\(part)' does not carry index \(i)") }
            return part[part.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard names.allSatisfy({ !$0.isEmpty }), Set(names).count == names.count else {
            throw declaration(key, "'\(raw)' is not a list of unique names")
        }
        return names
    }
    func declaration(_ key: String, _ message: String) -> ChartIssue {
        ChartIssue(.declaration, message, path: "/context/\(key)")
    }

    func flag(_ name: String) -> Bool { parameters[name]?.boolValue ?? false }
    func setting(_ name: String) throws -> Double {
        guard let value = parameters[name]?.numberValue else {
            throw ChartIssue(.schema, "missing parameter", path: "/parameters/\(name)")
        }
        return value
    }
    func choice(_ name: String) -> String { parameters[name]?.stringValue ?? "" }
    /// Source pixels become points once, here.
    func points(_ name: String) throws -> Double { try setting(name) * 0.75 }

    // MARK: Shared rules

    /// Names in order of first appearance.
    func names(_ field: String) throws -> [String] {
        var seen = Set<String>()
        return try rows.compactMap { let n = try $0.text(field); return seen.insert(n).inserted ? n : nil }
    }

    func unique(_ fields: String...) throws {
        var seen: [[JSONValue]: Int] = [:]
        for row in rows {
            let key = fields.map { row.values[$0] ?? .null }
            if let first = seen.updateValue(row.index, forKey: key) {
                throw row.issue(.duplicate, "\(fields.joined(separator: " and ")) already used by row \(first)", fields.last)
            }
        }
    }

    /// The declared order must name exactly the values that occur.
    func covers(_ declared: [String], _ key: String, field: String) throws {
        let known = Set(declared)
        if let row = try rows.first(where: { !known.contains(try $0.text(field)) }) {
            throw row.issue(.order, "'\(try row.text(field))' is not in \(key)", field)
        }
        let used = Set(try names(field))
        if let extra = declared.first(where: { !used.contains($0) }) {
            throw ChartIssue(.order, "\(key) names '\(extra)', which has no data", path: "/context/\(key)", identity: extra)
        }
    }

    func groups(_ field: String) throws -> [(name: String, rows: [Row])] {
        var order: [String] = []
        var map: [String: [Row]] = [:]
        for row in rows {
            let name = try row.text(field)
            if map[name] == nil { order.append(name) }
            map[name, default: []].append(row)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    /// Strictly increasing in input order.
    func increasing(_ rows: [Row], _ field: String) throws {
        for (a, b) in zip(rows, rows.dropFirst()) where try b.number(field) <= a.number(field) {
            throw b.issue(try b.number(field) == a.number(field) ? .duplicate : .order,
                          "\(field) must increase strictly in input order", field)
        }
    }

    func bounds(_ rows: [Row], _ fields: String...) throws {
        for row in rows {
            for (a, b) in zip(fields, fields.dropFirst()) where try row.number(a) > row.number(b) {
                throw row.issue(.range, "\(a) must not exceed \(b)", b)
            }
        }
    }

    /// Missing pairs of a two-way table, in declared order.
    func missingPairs(_ a: [String], _ first: String, _ b: [String], _ second: String) throws -> [(String, String)] {
        let used = Set(try rows.map { [try $0.text(first), try $0.text(second)] })
        guard a.count * b.count <= 1_000_000 else { throw ChartIssue(.limit, "the \(first) by \(second) table is too large", path: "/data") }
        return a.flatMap { x in b.compactMap { used.contains([x, $0]) ? nil : (x, $0) } }
    }

    func complete(_ a: [String], _ first: String, _ b: [String], _ second: String) throws {
        if let gap = try missingPairs(a, first, b, second).first {
            throw ChartIssue(.incomplete, "no row for \(first) '\(gap.0)' and \(second) '\(gap.1)'; a missing value is not zero",
                             path: "/data", identity: "\(gap.0) · \(gap.1)")
        }
    }

    func finite(_ value: Double, _ what: String) throws -> Double {
        guard value.isFinite else { throw ChartIssue(.range, "\(what) exceeds the finite range", path: "/data") }
        return value
    }
}

/// Collects a plan. Layers go to the current panel.
struct Builder {
    let input: Input
    let family: PlanFamily
    var panels: [Panel] = []
    var panelColumns = 1
    var legend: [LegendEntry] = []
    var colorScale: ColorScale?
    var notes: [String] = []
    var subject: String?
    var diagnostics: [ChartDiagnostic] = []
    var items: [ChartItem] = []

    init(_ input: Input, _ family: PlanFamily) {
        self.input = input
        self.family = family
        diagnostics = input.notices
    }

    func text(_ value: Double) -> String { input.format.string(value) }
    /// A supplied value, with every digit.
    func exact(_ value: Double) -> String { input.format.exact(value) }

    mutating func panel(_ title: String? = nil, x: Axis, y: Axis, trailing: Axis? = nil, equalUnits: Bool = false) {
        panels.append(Panel(title: title, x: x, y: y, trailing: trailing, equalUnits: equalUnits, layers: []))
    }

    mutating func add(_ layer: Layer) {
        var layer = layer
        if case .lines(let lines) = layer {
            // One coordinate has a marker at most, but no line.
            let drawn = lines.filter { $0.points.count > 1 }
            diagnose(.invisible, lines.filter { $0.points.count < 2 }.map(\.id), "a single coordinate has no line")
            layer = .lines(drawn)
        }
        let empty: Bool = switch layer {
        case .bars(let i, _): i.isEmpty
        case .cells(let i): i.isEmpty
        case .blocks(let i): i.isEmpty
        case .lines(let i): i.isEmpty
        case .areas(let i): i.isEmpty
        case .points(let i): i.isEmpty
        case .rules(let i): i.isEmpty
        case .sectors(let i): i.isEmpty
        case .labels(let i): i.isEmpty
        case .shapes(let i): i.isEmpty
        case .arrows(let i): i.isEmpty
        case .images(let i): i.isEmpty
        }
        if !empty { panels[panels.count - 1].layers.append(layer) }
    }

    mutating func note(_ text: String) { notes.append(text) }

    mutating func diagnose(_ kind: ChartDiagnostic.Kind, _ message: String) {
        diagnostics.append(ChartDiagnostic(kind: kind, message: message))
    }

    /// Diagnoses a list without repeating every member.
    mutating func diagnose(_ kind: ChartDiagnostic.Kind, _ names: [String], _ message: String) {
        guard !names.isEmpty else { return }
        let shown = names.prefix(5).joined(separator: ", ")
        diagnose(kind, "\(message): \(shown)" + (names.count > 5 ? " and \(names.count - 5) more" : ""))
    }

    mutating func item(_ label: String, _ value: String, x: PlanValue, y: PlanValue) {
        items.append(ChartItem(id: items.count, panel: max(0, panels.count - 1), label: label, value: value, x: x, y: y))
    }

    /// An item for an input row, described by its own fields.
    mutating func item(_ row: Row, x: PlanValue, y: PlanValue, extra: String? = nil) {
        var labels: [String] = [], values: [String] = []
        for field in input.fields {
            switch row.values[field] {
            case .string(let s): labels.append(s)
            case .number(let n): values.append("\(field) \(exact(n))")
            case .null: values.append("\(field) missing")
            default: break
            }
        }
        item(labels.isEmpty ? "Row \(row.index + 1)" : labels.joined(separator: ", "),
             (values + [extra].compactMap(\.self)).joined(separator: ", "), x: x, y: y)
        items[items.count - 1].hint = input.hints[row.index]
        (items[items.count - 1].keys, items[items.count - 1].row) = (labels.count == 1 ? nil : labels, row.index)
    }

    // MARK: Axes

    func values(_ title: String, _ low: Double, _ high: Double, zero: Bool = false, grid: Bool = true, count: Int = 5) -> Axis {
        let (a, b) = zero ? (min(0, low), max(0, high)) : (low, high)
        let nice = Ticks.nice(a, b, count: count, format: input.format)
        return Axis(title, .number(lower: nice.lower, upper: nice.upper), ticks: nice.ticks, grid: grid)
    }

    func values(_ title: String, _ data: [Double], zero: Bool = false, grid: Bool = true, count: Int = 5) throws -> Axis {
        guard let low = data.min(), let high = data.max() else { throw ChartIssue(.incomplete, "no observed value", path: "/data") }
        return values(title, low, high, zero: zero, grid: grid, count: count)
    }

    func categories(_ title: String, _ names: [String]) -> Axis { Axis(title, .category(names)) }

    /// Numbered lanes with names, first lane on top (y = 0, -1, -2 …) or left (x = 0, 1, 2 …).
    func lanes(_ title: String, _ names: [String], vertical: Bool = true, pad: Double = 0.6) -> Axis {
        let last = Double(names.count - 1)
        return Axis(title, vertical ? .number(lower: -last - pad, upper: pad) : .number(lower: -pad, upper: last + pad),
                    ticks: names.enumerated().map { Tick(vertical ? (0.0 - Double($0)) : Double($0), $1) })
    }

    /// The same ticks with free room at both ends, as a share of the axis, for text beside the outermost marks.
    static func roomy(_ axis: Axis, below: Double, above: Double) -> Axis {
        guard case .number(let low, let high) = axis.scale else { return axis }
        var axis = axis
        axis.scale = .number(lower: low - (high - low) * below, upper: high + (high - low) * above)
        return axis
    }

    static let blank = Axis("", .number(lower: 0, upper: 1), hidden: true)
    func frame(_ low: Double, _ high: Double) -> Axis { Axis("", .number(lower: low, upper: high), hidden: true) }

    // MARK: Series identity

    enum SwatchKind { case fill, line, symbol }

    /// Assigns palette slots in the given order and writes the legend. The slot also fixes dash, symbol and key.
    mutating func series(_ names: [String], legend show: Bool = true, as kind: SwatchKind, opacity: Double = 1) -> [String: Int] {
        if show {
            for (i, name) in names.enumerated() {
                let swatch: LegendEntry.Swatch = switch kind {
                case .fill: .fill
                case .line: .line(.categorical(i))
                case .symbol: .symbol(.categorical(i))
                }
                legend.append(LegendEntry(label: name, paint: Paint(.categorical(i), opacity: opacity), swatch: swatch,
                                          key: kind == .fill ? Self.key(i) : nil))
            }
        }
        return Dictionary(uniqueKeysWithValues: names.enumerated().map { ($1, $0) })
    }

    static func key(_ index: Int) -> String {
        index < 26 ? String(UnicodeScalar(UInt8(65 + index))) : "\(index + 1)"
    }

    mutating func scale(_ kind: ColorScale.Kind, _ title: String, _ data: [Double], legend: Bool = true, log: Bool = false,
                        limit: Double? = nil) throws -> ColorScale {
        guard let low = data.min(), let high = data.max() else { throw ChartIssue(.incomplete, "no observed value", path: "/data") }
        var (a, b) = (low, high)
        if kind == .diverging {
            let extent = limit ?? max(abs(low), abs(high))
            (a, b) = (-extent, extent)
            if extent == 0 { (a, b) = (-1, 1) }
        }
        let ticks: [Tick] = if log || a == b {
            a == b ? [Tick(a, text(a))] : [Tick(a, text(a)), Tick(b, text(b))]
        } else if kind == .diverging {
            [Tick(a, input.format.string(a)), Tick(0, "0"), Tick(b, input.format.string(b))]
        } else {
            [Tick(a, text(a)), Tick(b, text(b))]
        }
        let scale = ColorScale(kind: kind, title: title, lower: a, upper: b, logarithmic: log, ticks: ticks)
        if legend { colorScale = scale }
        if a == b { diagnose(.comparability, "all values equal \(text(a)); the colour scale has a single step") }
        return scale
    }

    /// Lets x run down, the smallest on top, and y to the right. Values grow upwards on the page, so x changes its sign there.
    /// For charts of lines and points.
    mutating func turnDown() {
        func turned(_ x: PlanValue, _ y: PlanValue) -> (x: PlanValue, y: PlanValue) {
            guard case .number(let value) = x else { return (y, x) }
            return (y, .number(0 - value))
        }
        for i in panels.indices {
            (panels[i].x, panels[i].y) = (panels[i].y, panels[i].x)
            if case .number(let lower, let upper) = panels[i].y.scale { panels[i].y.scale = .number(lower: 0 - upper, upper: 0 - lower) }
            panels[i].y.ticks = panels[i].y.ticks.reversed().map { Tick(0 - $0.value, $0.label) }
            panels[i].layers = panels[i].layers.map { layer in
                switch layer {
                case .lines(var lines):
                    for l in lines.indices { lines[l].points = lines[l].points.map { PlanPoint($0.y, 0 - $0.x) } }
                    return .lines(lines)
                case .points(var points):
                    for p in points.indices { (points[p].x, points[p].y) = turned(points[p].x, points[p].y) }
                    return .points(points)
                default: return layer
                }
            }
        }
        for i in items.indices { (items[i].x, items[i].y) = turned(items[i].x, items[i].y) }
    }

    func done() -> ChartPlan {
        let fields = input.fields
        let rows = input.supplied.map { row in
            fields.map { field in
                switch row.values[field] {
                case .string(let s): s
                case .number(let n): exact(n)
                case .array(let a): a.compactMap(\.numberValue).map(exact).joined(separator: " ")
                default: ""
                }
            }
        }
        let frame = PixelFrame(width: Int(input.parameters["width"]?.numberValue ?? 640), height: Int(input.parameters["height"]?.numberValue ?? 360))
        var parts = [input.contract.purpose]
        parts.append(panels.count > 1 ? "\(panels.count) panels, \(items.count) data items." : "\(items.count) data item\(items.count == 1 ? "" : "s").")
        // The titles carry the units, which the items leave out.
        for (name, axes) in [("Horizontal axis", panels.map(\.x)), ("Vertical axis", panels.map(\.y)), ("Right axis", panels.compactMap(\.trailing))] {
            var titles: [String] = []
            for axis in axes where !axis.hidden && !axis.title.isEmpty && !titles.contains(axis.title) { titles.append(axis.title) }
            if !titles.isEmpty { parts.append("\(name): \(titles.joined(separator: ", ")).") }
        }
        if let colorScale { parts.append("Colour shows \(colorScale.title), \(text(colorScale.lower)) to \(text(colorScale.upper)).") }
        parts += notes.map { $0.hasSuffix(".") ? $0 : $0 + "." }
        parts += diagnostics.filter { $0.kind != .convention }.map { $0.message.prefix(1).uppercased() + $0.message.dropFirst() + "." }
        return ChartPlan(selector: input.selector, family: family, sourceFrame: frame, panels: panels, panelColumns: panelColumns,
                         legend: legend, colorScale: colorScale, notes: notes, subject: subject, diagnostics: diagnostics, items: items,
                         table: ChartTable(columns: fields, rows: rows), summary: parts.joined(separator: " "), numberFormat: input.format)
    }
}

/// Selector to planner. A selector without an entry is reported, never replaced by a similar one.
enum Planner {
    typealias Recipe = @Sendable (Input) throws -> ChartPlan

    static let recipes: [String: Recipe] = [cg03, cg04, cg05, cg06, cg07, cg08, cg09, cg10, cg11, cg12, cg17, cg18]
        .reduce(into: [:]) { $0.merge($1) { first, _ in first } }

    /// A key of an earlier version of the catalogue leads to the type of today. If its input changed too, the error says how.
    static func plan(_ request: ChartRequest, format: ChartNumberFormat) throws -> ChartPlan {
        guard let forward = try ChartContract.forward(from: request.selector) else { return try draw(request, format: format) }
        var current = request
        current.selector = forward.selector
        do { return try draw(current, format: format) } catch let issue as ChartIssue {
            guard issue.code == .schema, let change = forward.change else { throw issue }
            throw ChartIssue(issue.code, "\(issue.message); '\(request.selector)' is '\(forward.selector)' now: \(change)",
                             path: issue.path, row: issue.row, identity: issue.identity)
        }
    }

    private static func draw(_ request: ChartRequest, format: ChartNumberFormat) throws -> ChartPlan {
        let input = try Input(request, format: format)
        guard let recipe = recipes[request.selector] else {
            throw ChartIssue(.unsupported, "'\(request.selector)' has a contract but no renderer yet")
        }
        try Statements.check(input)
        var plan = try recipe(input)
        if !input.hints.isEmpty, plan.items.allSatisfy({ $0.hint == nil }) {
            throw ChartIssue(.unsupported, "'\(input.selector)' takes no texts for the pointer", path: "/interaction")
        }
        if let others = input.others { plan = others.drawn(in: plan) }
        var out = try plan.adding(annotations: request.annotations, valueBreak: request.valueBreak, input)
        if let table = request.dataTable { try out.add(DataTables.table(table, input, plan), from: table) }
        out.add(input.others?.note)
        return out
    }
}
