// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The numbers of a chart as a table that shares its places: one column under every column or point, or one row beside every bar.
/// The table takes over the names on that axis, the legend and the numbers at the marks.
public struct DataTable: Hashable, Sendable, Codable {
    /// One place on the axis across the values: a column of the table below, a row of the table beside.
    public struct Slot: Hashable, Sendable, Codable {
        public var place: PlanValue
        public var name: String
    }
    /// One series or measure: a row of the table below, a column of the table beside.
    public struct Line: Hashable, Sendable, Codable {
        public var name: String
        /// One text for every slot. An absent value is empty.
        public var cells: [String]
        /// The entry in the legend whose swatch stands before the name.
        public var legend: Int?
        /// The sum of the parts at every place.
        public var isTotal = false
        /// The sum over all places, at the end of the line.
        public var sum: String?
    }
    /// Rows beside horizontal bars instead of columns below.
    public var isBeside: Bool
    /// What the slots are, such as a unit of time. Often empty.
    public var title: String
    public var slots: [Slot]
    public var lines: [Line]
    /// Numbers at the marks repeat the table. Shares are other numbers and stay.
    var repeatsLabels: Bool
    /// The only measure has the name of the value axis.
    var namesAxis: Bool
}

/// Reads `dataTable` of a request and builds the table from the rows that the planner has checked.
enum DataTables {
    /// How the rows of a profile lead to the lines of its table.
    private struct Source: Sendable {
        enum Lines: Sendable {
            /// One measure.
            case single(String)
            /// One line for every name in `part`.
            case parts(String, value: String)
            /// Several measures in one row.
            case measures(@Sendable (Input) throws -> [Draft])
        }
        var place: String
        var lines: Lines
        /// The first part lies at the bottom, so it is the last row below.
        var stacks = false
        /// Places are numbers, joined by lines or areas.
        var points = false
        /// Places are the rows in their order. Their names may repeat.
        var byRow = false
        /// The values of this chart may be summed up.
        var adds = false
        /// The chart shows shares, the table amounts.
        var showsShares = false
    }
    /// A line whose numbers are not written yet.
    struct Draft: Sendable {
        var name: String
        /// By the key of the slot.
        var values: [String: Double] = [:]
        var texts: [String: String] = [:]
        /// The label in the legend, or its beginning.
        var legend: String?
        var signed = false
        /// Another unit than the chart, with its own decimal places.
        var isOwn = false
        var isTotal = false
    }

    private static let sources: [String: Source] = [
        "keyed-measures/bar/vertical-category-column": Source(place: "category", lines: .single("value"), adds: true),
        "keyed-measures/bar/horizontal-ranked-bar": Source(place: "category", lines: .single("value"), adds: true),
        "keyed-measures/bar/diverging-bar": Source(place: "category", lines: .single("value"), adds: true),
        "keyed-measures/bar/grouped-column": Source(place: "category", lines: .parts("segment", value: "value"), adds: true),
        "keyed-measures/bar/stacked-absolute-column": Source(place: "category", lines: .parts("segment", value: "value"), stacks: true, adds: true),
        "keyed-measures/bar/stacked-proportion-column": Source(place: "category", lines: .parts("segment", value: "value"), stacks: true, adds: true, showsShares: true),
        "keyed-measures/bar/horizontal-stacked-composition": Source(place: "category", lines: .parts("component", value: "value"), stacks: true, adds: true),
        "keyed-measures/bar/horizontal-stacked-proportion": Source(place: "category", lines: .parts("component", value: "value"), stacks: true, adds: true, showsShares: true),
        "keyed-measures/bar/diverging-stacked-bar": Source(place: "category", lines: .parts("component", value: "value"), adds: true),
        "keyed-measures/bar/overlapping-category-bars": Source(place: "category", lines: .parts("group", value: "value")),
        "keyed-measures/bar/population-pyramid": Source(place: "stratum", lines: .measures(cohorts), adds: true),
        "keyed-measures/bullet/target-bullet": Source(place: "category", lines: .measures { try compared($0, "category", ("actual", "Actual"), ("target", "Target")) }),
        "keyed-measures/dot/category-dot": Source(place: "category", lines: .single("value"), adds: true),
        "keyed-measures/dot/lollipop-comparison": Source(place: "category", lines: .single("value"), adds: true),
        "keyed-measures/dot/category-range-comparison": Source(place: "category", lines: .parts("measure", value: "value")),
        "keyed-measures/dot/category-change-arrow": Source(place: "category", lines: .measures(change)),
        "keyed-measures/marimekko/marimekko": Source(place: "group", lines: .parts("component", value: "value"), stacks: true, adds: true, showsShares: true),
        "keyed-measures/unit/isotype-unit": Source(place: "category", lines: .single("value"), adds: true),
        "indexed-series/bar/ordinal-period-column": Source(place: "period", lines: .single("value"), adds: true),
        "indexed-series/bar/temporal-period-column": Source(place: "start", lines: .single("value"), byRow: true, adds: true),
        "indexed-series/bar/consecutive-period-change": Source(place: "period", lines: .measures(steps)),
        "indexed-series/waterfall/waterfall-contributions": Source(place: "step", lines: .measures(levels)),
        "indexed-series/area/overlapping-area-series": Source(place: "x", lines: .parts("series", value: "value"), points: true, adds: true),
        "indexed-series/area/stacked-absolute-area": Source(place: "x", lines: .parts("series", value: "value"), stacks: true, points: true, adds: true),
        "indexed-series/area/stacked-proportion-area": Source(place: "x", lines: .parts("series", value: "value"), stacks: true, points: true, adds: true, showsShares: true),
        "indexed-series/line/numeric-multiseries-line": Source(place: "x", lines: .parts("series", value: "y"), points: true, adds: true),
        "indexed-series/line/series-with-reference": Source(place: "x", lines: .measures { try compared($0, "x", ("actual", "Actual"), ("reference", "Reference")) }, points: true),
        "indexed-series/index/relative-index-line": Source(place: "x", lines: .parts("series", value: "index"), points: true),
        "indexed-series/difference/difference-area": Source(place: "x", lines: .measures { try compared($0, "x", ("actual", "Actual"), ("reference", "Reference")) }, points: true),
        "indexed-series/difference/forecast-interval-bands": Source(place: "x", lines: .measures(band), points: true),
        "sample-populations/estimate-interval/mean-error-band": Source(place: "x", lines: .measures(band), points: true),
        "sample-populations/box/prepared-boxplot": Source(place: "group", lines: .measures(boxes)),
        "sample-populations/box/grouped-sample-boxplot": Source(place: "group", lines: .measures(samples)),
        "sample-populations/estimate-interval/forest-effect-interval": Source(place: "group", lines: .measures(intervals), byRow: true),
        "sample-populations/estimate-interval/point-interval-estimate": Source(place: "group", lines: .measures(intervals), byRow: true),
        "indexed-series/funnel/ordered-stage-funnel": Source(place: "stage", lines: .measures(stages)),
        "indexed-series/funnel/stage-funnel-comparison": Source(place: "stage", lines: .measures { try compared($0, "stage", ("value", "Observed"), ("target", "Target")) }),
        "indexed-series/timeline/interval-timeline": Source(place: "label", lines: .measures(spans), byRow: true),
    ]
    static var selectors: Set<String> { Set(sources.keys) }

    private struct Settings {
        var total = false
        var columns: [(name: String, values: [JSONValue])] = []
    }

    /// `nil` where the request asks for no table.
    static func table(_ value: JSONValue, _ input: Input, _ plan: ChartPlan) throws -> DataTable? {
        guard let settings = try settings(value, rows: input.supplied.count) else { return nil }
        guard let source = sources[input.selector], plan.panels.count == 1 else {
            throw ChartIssue(.unsupported, "'\(input.selector)' takes no data table", path: "/dataTable")
        }
        let panel = plan.panels[0]
        guard !source.points || input.choice("orientation") != "vertical" else { throw ChartIssue(.unsupported, "a line that runs down takes no data table", path: "/dataTable") }
        guard !settings.total || source.adds else { throw ChartIssue(.unsupported, "the values of '\(input.selector)' have no total", path: "/dataTable/total") }
        let (slots, keys, isBeside) = try places(source, input, panel)
        let valueAxis = isBeside ? panel.x : panel.y
        var drafts = try drafts(source, input, axis: valueAxis.title)
        // Beside a stack the parts follow each other as in the bar. Below, the upper part comes first.
        if source.stacks, !isBeside { drafts.reverse() }
        let isSingle = if case .single = source.lines { true } else { false }
        var sums: [Double]?
        if settings.total {
            if drafts.count > 1 {
                let all = try Dictionary(uniqueKeysWithValues: keys.map { key in (key, try input.finite(drafts.compactMap { $0.values[key] }.reduce(0, +), "a total")) })
                drafts.append(Draft(name: "Total", values: all, isTotal: true))
            } else { sums = [try input.finite(drafts[0].values.values.reduce(0, +), "the total")] }
        }
        // One unit has one number of decimal places, so the points stand below each other.
        let format = input.format, digits = decimals(drafts.filter { !$0.isOwn && !$0.isTotal }.flatMap { Array($0.values.values) }, format)
        var lines = drafts.map { draft in
            let own = draft.isOwn ? decimals(Array(draft.values.values), format) : digits
            let cells = keys.map { key in draft.texts[key] ?? draft.values[key].map { number($0, own, format, signed: draft.signed) } ?? "" }
            let entry = draft.legend.flatMap { label in plan.legend.firstIndex { $0.label == label } ?? plan.legend.firstIndex { $0.label.hasPrefix(label + ":") || $0.label.hasPrefix(label + ",") } }
            return DataTable.Line(name: draft.name, cells: cells, legend: entry, isTotal: draft.isTotal)
        }
        if let sums { lines[0].sum = number(sums[0], digits, format) }
        lines += try settings.columns.enumerated().map { try extra($1.name, $1.values, "/dataTable/columns/\($0)", source, input, keys) }
        return DataTable(isBeside: isBeside, title: isBeside ? panel.y.title : panel.x.title, slots: slots, lines: lines,
                         repeatsLabels: !source.showsShares, namesAxis: isSingle && !valueAxis.title.isEmpty)
    }

    private static func settings(_ value: JSONValue, rows: Int) throws -> Settings? {
        if let flag = value.boolValue { return flag ? Settings() : nil }
        guard let members = value.objectValue else { throw ChartIssue(.schema, "expected true, false or an object", path: "/dataTable") }
        if let extra = members.keys.sorted().first(where: { !["total", "columns"].contains($0) }) { throw ChartIssue(.schema, "unknown field '\(extra)'", path: "/dataTable/\(extra)") }
        var out = Settings()
        if let total = members["total"] {
            guard let flag = total.boolValue else { throw ChartIssue(.schema, "expected true or false", path: "/dataTable/total") }
            out.total = flag
        }
        guard let columns = members["columns"] else { return out }
        guard let list = columns.arrayValue else { throw ChartIssue(.schema, "expected a list", path: "/dataTable/columns") }
        guard list.count <= 6 else { throw ChartIssue(.limit, "\(list.count) further columns exceed the limit of 6", path: "/dataTable/columns") }
        for (i, column) in list.enumerated() {
            let path = "/dataTable/columns/\(i)"
            guard let own = column.objectValue, Set(own.keys) == ["name", "values"], let name = own["name"]?.stringValue, !name.isEmpty, let values = own["values"]?.arrayValue else {
                throw ChartIssue(.schema, "a column has a name and values", path: path)
            }
            guard values.count == rows else { throw ChartIssue(.incomplete, "'\(name)' has \(values.count) values for \(rows) rows of data", path: "\(path)/values", identity: name) }
            guard !out.columns.contains(where: { $0.name == name }) else { throw ChartIssue(.duplicate, "'\(name)' is listed twice", path: "\(path)/name", identity: name) }
            if let bad = values.firstIndex(where: { $0 != .null && $0.numberValue == nil && $0.stringValue == nil }) {
                throw ChartIssue(.schema, "expected a number, a text or null", path: "\(path)/values/\(bad)", identity: name)
            }
            out.columns.append((name, values))
        }
        return out
    }

    /// A further column has one value for every place, however many rows of data the place has.
    private static func extra(_ name: String, _ values: [JSONValue], _ path: String, _ source: Source, _ input: Input, _ keys: [String]) throws -> DataTable.Line {
        var found: [String: JSONValue] = [:]
        for row in input.supplied where values[row.index] != .null {
            let key = try key(row, source, input), value = values[row.index]
            if let first = found.updateValue(value, forKey: key), first != value {
                throw ChartIssue(.duplicate, "'\(name)' has several values at '\(key)'", path: "\(path)/values/\(row.index)", row: row.index, identity: key)
            }
        }
        let digits = decimals(found.values.compactMap(\.numberValue), input.format)
        return DataTable.Line(name: name, cells: keys.map { key in found[key].map { $0.numberValue.map { number($0, digits, input.format) } ?? $0.stringValue ?? "" } ?? "" })
    }

    // MARK: Places

    private static func key(_ row: Row, _ source: Source, _ input: Input) throws -> String {
        source.byRow ? "\(row.index)" : try name(row, source.place, input)
    }
    private static func name(_ row: Row, _ field: String, _ input: Input) throws -> String {
        try row.values[field]?.stringValue ?? input.format.string(row.number(field))
    }

    private static func places(_ source: Source, _ input: Input, _ panel: Panel) throws -> (slots: [DataTable.Slot], keys: [String], isBeside: Bool) {
        if source.points {
            let all = Set(try input.rows.map { try $0.number(source.place) }).sorted()
            return (all.map { .init(place: .number($0), name: place($0, input.format)) }, all.map(input.format.string), false)
        }
        if input.selector == "indexed-series/bar/temporal-period-column" {
            let blocks = panel.layers.flatMap { if case .blocks(let blocks) = $0 { blocks } else { [Layer.Block]() } }
            let slots = try input.rows.map { row -> DataTable.Slot in
                guard let block = blocks.first(where: { $0.id == "row\(row.index)" }) else { throw row.issue(.incomplete, "the period has no column", "start") }
                return .init(place: .number((block.x1 + block.x2) / 2), name: period(try row.text("start"), try row.text("end")))
            }
            return (slots, input.rows.map { "\($0.index)" }, false)
        }
        for (axis, isBeside) in [(panel.y, true), (panel.x, false)] {
            guard case .category(let names) = axis.scale else { continue }
            return (names.map { .init(place: .category($0), name: $0) }, source.byRow ? names.indices.map { "\($0)" } : names, isBeside)
        }
        // Lanes, and columns as wide as their share, have a tick in their middle.
        let isBeside = input.selector != "keyed-measures/marimekko/marimekko", ticks = (isBeside ? panel.y : panel.x).ticks
        let keys = source.byRow ? ticks.indices.map { "\($0)" } : isBeside ? ticks.map(\.label) : try input.names(source.place)
        guard keys.count == ticks.count else { throw ChartIssue(.unsupported, "the names of these columns do not lead to the data", path: "/dataTable") }
        return (ticks.map { .init(place: .number($0.value), name: $0.label) }, keys, isBeside)
    }

    /// Whole numbers of four digits are years more often than amounts, and stand without a separator.
    private static func place(_ value: Double, _ format: ChartNumberFormat) -> String {
        value == value.rounded() && (1000..<10_000).contains(value) ? "\(Int(value))" : format.exact(value)
    }

    /// A whole year by its number, whole months by the first of them, every other period by its first day. The width of the column shows its length.
    static func period(_ start: String, _ end: String) -> String {
        guard let from = CivilDate(start), let to = CivilDate(end), from.day == 1, to.day == 1 else { return start }
        let months = (to.year - from.year) * 12 + to.month - from.month
        return months % 12 == 0 && from.month == 1 ? String(start.prefix(4)) : String(start.prefix(7))
    }

    // MARK: Lines

    private static func drafts(_ source: Source, _ input: Input, axis: String) throws -> [Draft] {
        func values(_ rows: [Row], _ field: String) throws -> [String: Double] {
            try rows.reduce(into: [:]) { out, row in
                guard let value = row.optional(field) else { throw row.issue(.incomplete, "the table needs the field '\(field)'", field) }
                out[try key(row, source, input)] = value
            }
        }
        switch source.lines {
        case .single(let field): return [Draft(name: axis.isEmpty ? "Value" : axis, values: try values(input.rows, field))]
        case .measures(let measures): return try measures(input)
        case .parts(let field, let value):
            let declared = ["segmentOrder", "componentOrder", "seriesOrder"].compactMap { input.context[$0]?.arrayValue?.compactMap(\.stringValue) }.first, found = try input.names(field)
            let names = declared.map { Set($0) == Set(found) ? $0 : found } ?? found
            return try names.map { name in Draft(name: name, values: try values(input.rows.filter { try $0.text(field) == name }, value), legend: name) }
        }
    }

    private static func line(_ name: String, _ input: Input, _ place: String, legend: String? = nil, signed: Bool = false, own: Bool = false, _ value: (Row) throws -> Double?) throws -> Draft {
        var out = Draft(name: name, legend: legend, signed: signed, isOwn: own)
        for row in input.rows { out.values[try self.name(row, place, input)] = try value(row) }
        return out
    }

    private static func compared(_ input: Input, _ place: String, _ first: (field: String, name: String), _ second: (field: String, name: String)) throws -> [Draft] {
        try [line(first.name, input, place, legend: first.name) { try $0.number(first.field) }, line(second.name, input, place, legend: second.name) { try $0.number(second.field) },
             line("Difference", input, place, signed: true) { try $0.number(first.field) - $0.number(second.field) }]
    }
    @Sendable private static func change(_ input: Input) throws -> [Draft] {
        let earlier = try input.text("earlier"), later = try input.text("later")
        return try [line(earlier, input, "category", legend: earlier) { try $0.number("before") }, line(later, input, "category", legend: later) { try $0.number("after") },
                    line("Change", input, "category", signed: true) { try $0.number("after") - $0.number("before") }]
    }
    @Sendable private static func cohorts(_ input: Input) throws -> [Draft] {
        try ["left", "right"].map { side in
            let name = try input.text("\(side)Cohort")
            return Draft(name: name, values: try input.rows.reduce(into: [:]) { if try $1.text("side") == side { $0[try $1.text("stratum")] = try $1.number("count") } }, legend: name)
        }
    }
    @Sendable private static func steps(_ input: Input) throws -> [Draft] {
        let values = try input.rows.map { try $0.number("value") }, unit = input.title("unit")
        return try [line(unit.isEmpty ? "Value" : unit, input, "period") { try $0.number("value") },
                    line("Change", input, "period", signed: true) { $0.index == 0 ? nil : values[$0.index] - values[$0.index - 1] }]
    }
    @Sendable private static func levels(_ input: Input) throws -> [Draft] {
        if input.rows.contains(where: { $0.values["part"] != nil }) { return try partsOfLevels(input) }
        return try [line("Change", input, "step", signed: true) { try $0.text("kind") == "total" ? nil : try $0.number("end") - $0.number("start") }, line("Level", input, "step") { try $0.number("end") }]
    }
    /// A line for every part, the upper one first as in the stacks, and the level after each step.
    private static func partsOfLevels(_ input: Input) throws -> [Draft] {
        let parts = try input.rows.reduce(into: [String]()) { out, row in
            if row.values["part"] != nil, case let name = try row.text("part"), !out.contains(name) { out.append(name) }
        }
        let level = try line("Level", input, "step") { try $0.number("end") }
        return try parts.reversed().map { part in
            var out = Draft(name: part, legend: part)
            // The bounds are sums, and their difference has noise that the value of the row does not have.
            for row in input.rows where row.values["part"]?.stringValue == part {
                let start = try row.number("start"), end = try row.number("end")
                out.values[try row.text("step")] = row.optional("value") ?? ((end - start) * 1e9).rounded() / 1e9
            }
            return out
        } + [level]
    }
    @Sendable private static func band(_ input: Input) throws -> [Draft] {
        try [("Upper", "upper"), ("Estimate", "estimate"), ("Lower", "lower")].map { name, field in try line(name, input, "x") { try $0.number(field) } }
    }
    @Sendable private static func boxes(_ input: Input) throws -> [Draft] {
        try [("High", "high"), ("Upper quartile", "q3"), ("Median", "median"), ("Lower quartile", "q1"), ("Low", "low")].map { name, field in try line(name, input, "group") { try $0.number(field) } }
    }
    @Sendable private static func samples(_ input: Input) throws -> [Draft] {
        let groups = try input.groups("group").map { group in (name: group.name, count: group.rows.count, box: Planner.box(group.name, try group.rows.map { try $0.number("value") })) }
        // Quartiles of rounded observations are calculated numbers and need no more than one further digit.
        let digits = decimals(try input.rows.map { try $0.number("value") }, input.format).map { $0 + 1 } ?? 6, scale = pow(10, Double(digits))
        func one(_ name: String, own: Bool = false, _ value: (Int, Planner.Box) -> Double) -> Draft {
            Draft(name: name, values: Dictionary(uniqueKeysWithValues: groups.map { ($0.name, (value($0.count, $0.box) * scale).rounded() / scale) }), isOwn: own)
        }
        return [one("Upper quartile") { $1.q3 }, one("Median") { $1.median }, one("Lower quartile") { $1.q1 }, one("Observations", own: true) { count, _ in Double(count) }]
    }
    @Sendable private static func intervals(_ input: Input) throws -> [Draft] {
        let format = input.format, digits = decimals(try input.rows.flatMap { try [$0.number("estimate"), $0.number("lower"), $0.number("upper")] }, format)
        var estimate = Draft(name: "Estimate"), interval = Draft(name: "Interval")
        for row in input.rows {
            estimate.texts["\(row.index)"] = number(try row.number("estimate"), digits, format)
            interval.texts["\(row.index)"] = "[\(number(try row.number("lower"), digits, format)); \(number(try row.number("upper"), digits, format))]"
        }
        return [estimate, interval]
    }
    @Sendable private static func stages(_ input: Input) throws -> [Draft] {
        let unit = input.title("unit"), values = Dictionary(uniqueKeysWithValues: try input.rows.map { (try $0.text("stage"), try $0.number("value")) }), order = try input.list("order")
        func shares(_ name: String, _ base: (Int) -> Int?) -> Draft {
            var out = Draft(name: name)
            for (i, stage) in order.enumerated() {
                guard let j = base(i), let own = values[stage], let whole = values[order[j]], whole > 0 else { continue }
                out.texts[stage] = number((own / whole * 1000).rounded() / 10, 1, input.format) + "\u{A0}%"
            }
            return out
        }
        return [try line(unit.isEmpty ? "Value" : unit, input, "stage") { try $0.number("value") }, shares("of first") { _ in 0 }, shares("of previous") { $0 == 0 ? nil : $0 - 1 }]
    }
    @Sendable private static func spans(_ input: Input) throws -> [Draft] {
        let time = try CivilTime(calendar: try input.text("calendar"), timeZone: try input.text("timeZone")), spans = try Planner.dates(input, time)
        var start = Draft(name: "Start"), end = Draft(name: "End"), days = Draft(name: "Days", isOwn: true)
        for (row, span) in zip(input.rows, spans) {
            let key = "\(row.index)"
            (start.texts[key], end.texts[key], days.values[key]) = (span.from.text, span.to.text, (span.end - span.start).rounded())
        }
        return [start, end, days]
    }

    // MARK: Numbers

    /// The most decimal places among the values, or `nil` where one of them needs scientific notation or many digits.
    static func decimals(_ values: [Double], _ format: ChartNumberFormat) -> Int? {
        var most = 0
        for value in values {
            let text = format.string(value)
            guard !text.contains("e") else { return nil }
            most = max(most, text.range(of: format.decimalSeparator, options: .backwards).map { text.distance(from: $0.upperBound, to: text.endIndex) } ?? 0)
        }
        return most <= 6 ? most : nil
    }

    static func number(_ value: Double, _ digits: Int?, _ format: ChartNumberFormat, signed: Bool = false) -> String {
        var text = format.string(value)
        if let digits, !text.contains("e") {
            let scale = pow(10, Double(digits)), rounded = (value * scale).rounded() / scale
            text = format.string(rounded == 0 ? 0 : rounded)
            let own = text.range(of: format.decimalSeparator, options: .backwards).map { text.distance(from: $0.upperBound, to: text.endIndex) } ?? 0
            if own < digits { text += (own == 0 ? format.decimalSeparator : "") + String(repeating: "0", count: digits - own) }
        }
        return (signed && value > 0 ? "+" : "") + format.grouped(text)
    }
}
