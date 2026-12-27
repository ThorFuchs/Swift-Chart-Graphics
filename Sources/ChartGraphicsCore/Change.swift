// SPDX-License-Identifier: Apache-2.0
import Foundation

/// An arrow between two marks with the change from one to the other. The number always comes from the data.
public struct Change: Hashable, Sendable, Codable {
    public enum Form: String, Hashable, Sendable, Codable, CaseIterable {
        /// Runs parallel to the axes.
        case angled
        /// One straight line.
        case straight
    }
    public enum Position: String, Hashable, Sendable, Codable, CaseIterable {
        /// Beyond the ends of the marks, clear of everything between them.
        case above
        /// From the middle of one mark to the middle of the other. Points of a line are joined directly.
        case middle
    }
    /// The mark at one end.
    public struct End: Hashable, Sendable, Codable {
        /// The name or number on the axis across the values.
        public var place: PlanValue
        /// From the middle of a category, in parts of its band.
        public var shift: Double
        /// The segment or series of the mark. `nil` where the place alone names it.
        public var part: String?
        /// The bounds of the mark on the value axis. A point has two equal ones.
        public var low: Double, high: Double
        /// Whether other marks may lie over this one, as with points of several lines.
        public var isPoint: Bool
    }
    public var from: End, to: End
    public var text: String
    public var form: Form
    public var position: Position
    /// The values run to the right.
    public var horizontal: Bool
}

/// Reads `annotations` of a request and attaches them to the marks of a plan.
enum Annotations {
    /// How the rows of a profile lead to its marks.
    private struct Source {
        var place: String
        var part: String?
        var value = "value"
        /// The parts of one place add up to one mark.
        var stacks = false
        /// A row is a point of a line.
        var points = false
    }
    private static let sources: [String: Source] = [
        "keyed-measures/bar/vertical-category-column": Source(place: "category"),
        "keyed-measures/bar/horizontal-ranked-bar": Source(place: "category"),
        "keyed-measures/bar/grouped-column": Source(place: "category", part: "segment"),
        "keyed-measures/bar/stacked-absolute-column": Source(place: "category", part: "segment", stacks: true),
        "keyed-measures/bar/horizontal-stacked-composition": Source(place: "category", part: "component", stacks: true),
        "indexed-series/bar/ordinal-period-column": Source(place: "period"),
        "indexed-series/bar/temporal-period-column": Source(place: "start"),
        // A step stands for the level that it leads to.
        "indexed-series/waterfall/waterfall-contributions": Source(place: "step", value: "end"),
        "indexed-series/line/numeric-line": Source(place: "x", value: "y", points: true),
        "indexed-series/line/numeric-multiseries-line": Source(place: "x", part: "series", value: "y", points: true),
    ]
    static var selectors: Set<String> { Set(sources.keys) }

    /// What the annotations add to a panel, with a sentence for each in the order of the request.
    struct Read { var changes: [Change] = [], lines: [ValueLine] = [], sentences: [String] = [] }

    static func read(_ annotations: JSONValue, _ input: Input, _ panel: Panel) throws -> Read {
        guard let list = annotations.arrayValue else { throw ChartIssue(.schema, "expected a list", path: "/annotations") }
        guard !list.isEmpty else { return Read() }
        guard list.count <= 12 else { throw ChartIssue(.limit, "\(list.count) annotations exceed the limit of 12", path: "/annotations") }
        guard let source = sources[input.selector] else {
            throw ChartIssue(.unsupported, "'\(input.selector)' takes no annotations", path: "/annotations")
        }
        var out = Read()
        for (i, annotation) in list.enumerated() {
            let path = "/annotations/\(i)"
            guard let members = annotation.objectValue else { throw ChartIssue(.schema, "expected an object", path: path) }
            guard let kind = members["kind"] else { throw ChartIssue(.schema, "'kind' is missing", path: path) }
            switch kind.stringValue {
            case "change":
                let change = try change(annotation, path, source, input, panel)
                out.changes.append(change)
                out.sentences.append("From \(name(annotation["from"], input)) to \(name(annotation["to"], input)): \(change.text).")
            case "valueLine":
                let line = try line(members, path, source, input, panel)
                out.lines.append(line)
                out.sentences.append("A line marks \(line.text).")
            default: throw ChartIssue(.schema, "expected one of change, valueLine", path: "\(path)/kind")
            }
        }
        return out
    }

    private static func name(_ end: JSONValue?, _ input: Input) -> String {
        let members = end?.objectValue ?? [:]
        return members.keys.sorted().compactMap { key -> String? in
            if let number = members[key]?.numberValue { return input.format.exact(number) }
            return members[key]?.stringValue
        }.joined(separator: ", ")
    }

    // MARK: Lines at a value

    private static func line(_ members: [String: JSONValue], _ path: String, _ source: Source, _ input: Input, _ panel: Panel) throws -> ValueLine {
        let known = ["kind", "at", "of", "label"]
        if let extra = members.keys.sorted().first(where: { !known.contains($0) }) { throw ChartIssue(.schema, "unknown field '\(extra)'", path: "\(path)/\(extra)") }
        guard !source.points || input.choice("orientation") != "vertical" else { throw ChartIssue(.unsupported, "a line that runs down takes no value line", path: path) }
        var label = ""
        if let value = members["label"] {
            guard let text = value.stringValue?.trimmingCharacters(in: .whitespaces), !text.isEmpty, text.count <= 60, !text.contains(where: \.isNewline) else {
                throw ChartIssue(.schema, "expected one line of text with up to 60 characters", path: "\(path)/label")
            }
            label = text
        }
        var horizontal = false
        for case .bars(_, let turned) in panel.layers { horizontal = turned }
        func made(_ value: Double, _ sign: String, digits: Int? = nil) -> ValueLine {
            let scale = pow(10, Double(digits ?? 0)), shown = digits == nil ? value : (value * scale).rounded() / scale
            let number = input.format.grouped(input.format.string(shown)), words = label.isEmpty ? sign : label
            return ValueLine(value: value, text: words.isEmpty ? number : "\(words) \(number)", horizontal: horizontal)
        }
        if let value = members["at"]?.numberValue {
            guard value.isFinite else { throw ChartIssue(.schema, "expected a number", path: "\(path)/at") }
            guard members["of"] == nil else { throw ChartIssue(.schema, "'of' chooses the values of a mean or median", path: "\(path)/of") }
            return made(value, "")
        }
        guard let kind = members["at"]?.stringValue, ["mean", "median"].contains(kind) else { throw ChartIssue(.schema, "expected mean, median or a number", path: "\(path)/at") }
        // The levels of a waterfall are sums on the way, and their mean says nothing.
        guard source.value != "end" else { throw ChartIssue(.unsupported, "the steps of a waterfall have no \(kind); use a number", path: "\(path)/at") }
        var rows = input.rows
        if let of = members["of"] {
            guard let part = source.part, !source.stacks else { throw ChartIssue(.unsupported, "only groups beside each other and several lines take 'of'", path: "\(path)/of") }
            guard let wanted = of.objectValue, wanted.count == 1, let name = wanted[part] else { throw ChartIssue(.schema, "expected the \(part)", path: "\(path)/of") }
            rows = rows.filter { $0.values[part] == name }
            guard !rows.isEmpty else { throw ChartIssue(.reference, "no data point has this \(part)", path: "\(path)/of/\(part)") }
        }
        var values: [Double] = []
        if source.stacks {
            // A stack counts once, with its whole length.
            var sums: [JSONValue: Double] = [:], order: [JSONValue] = []
            for row in rows {
                guard let place = row.values[source.place], let value = row.optional(source.value) else { continue }
                if sums[place] == nil { order.append(place) }
                sums[place, default: 0] += value
            }
            values = order.compactMap { sums[$0] }
        } else { values = rows.compactMap { $0.optional(source.value) } }
        guard !values.isEmpty else { throw ChartIssue(.incomplete, "there is no value for a \(kind)", path: "\(path)/at") }
        // One decimal more than the data have. More would claim a precision that they don't.
        let digits = 1 + ((0...6).first { digits in
            values.allSatisfy { let scaled = $0 * pow(10, Double(digits)); return abs(scaled - scaled.rounded()) < 1e-6 * max(1, abs(scaled)) }
        } ?? 6)
        if kind == "mean" { return made(try input.finite(values.reduce(0, +) / Double(values.count), "the mean"), "\u{D8}", digits: digits) }
        let sorted = values.sorted(), middle = sorted.count / 2
        return made(sorted.count % 2 == 1 ? sorted[middle] : sorted[middle - 1] / 2 + sorted[middle] / 2, "Median", digits: digits)
    }

    private static func change(_ value: JSONValue, _ path: String, _ source: Source, _ input: Input, _ panel: Panel) throws -> Change {
        guard let members = value.objectValue else { throw ChartIssue(.schema, "expected an object", path: path) }
        let known = ["kind", "from", "to", "show", "form", "position"]
        if let extra = members.keys.sorted().first(where: { !known.contains($0) }) { throw ChartIssue(.schema, "unknown field '\(extra)'", path: "\(path)/\(extra)") }
        func choice(_ name: String, _ choices: [String], _ standard: String? = nil) throws -> String {
            guard let value = members[name] ?? standard.map({ .string($0) }) else { throw ChartIssue(.schema, "'\(name)' is missing", path: path) }
            guard let text = value.stringValue, choices.contains(text) else { throw ChartIssue(.schema, "expected one of \(choices.joined(separator: ", "))", path: "\(path)/\(name)") }
            return text
        }
        _ = try choice("kind", ["change"])
        let show = try choice("show", ["percent", "absolute", "both", "annualGrowth"], "percent")
        let form = try choice("form", Change.Form.allCases.map(\.rawValue), "angled"), isPiece = source.stacks && ["from", "to"].contains { end in source.part.map { members[end]?[$0] != nil } ?? false }
        let position = try choice("position", Change.Position.allCases.map(\.rawValue), isPiece ? "middle" : "above")
        let from = try end(members["from"], "\(path)/from", source, input, panel), to = try end(members["to"], "\(path)/to", source, input, panel)
        // Over a stack the arrow would seem to compare the totals.
        guard !isPiece || position == "middle" else { throw ChartIssue(.unsupported, "an arrow between pieces of stacks runs through their middle", path: "\(path)/position") }
        guard from.rows != to.rows else { throw ChartIssue(.reference, "both ends are the same mark", path: "\(path)/to") }
        let text = try text(show, from, to, input, path)
        return Change(from: from.end, to: to.end, text: text, form: Change.Form(rawValue: form) ?? .angled, position: Change.Position(rawValue: position) ?? .above, horizontal: from.horizontal)
    }

    private struct Found {
        var rows: [Int], value: Double, place: JSONValue?, end: Change.End, horizontal: Bool
    }

    private static func end(_ value: JSONValue?, _ path: String, _ source: Source, _ input: Input, _ panel: Panel) throws -> Found {
        guard let wanted = value?.objectValue, !wanted.isEmpty else { throw ChartIssue(.schema, "expected the values that name a mark", path: path) }
        let fields = [source.place] + [source.part].compactMap { $0 }
        if let extra = wanted.keys.sorted().first(where: { !fields.contains($0) }) {
            throw ChartIssue(.schema, "'\(extra)' does not name a mark; use \(fields.joined(separator: " and "))", path: "\(path)/\(extra)")
        }
        guard wanted[source.place] != nil else { throw ChartIssue(.schema, "'\(source.place)' is missing", path: path) }
        let rows = input.rows.filter { row in wanted.allSatisfy { row.values[$0] == $1 } }
        guard let first = rows.first else { throw ChartIssue(.reference, "no data point has these values", path: path) }
        guard rows.count == 1 || source.stacks || source.value == "end" else {
            throw ChartIssue(.reference, "\(rows.count) data points have these values" + (source.part.map { wanted[$0] == nil ? "; name the \($0) too" : "" } ?? ""), path: path)
        }
        let numbers = try rows.map { row in
            guard let number = row.optional(source.value) else { throw ChartIssue(.incomplete, "the data point has no value", path: path) }
            return number
        }
        // The parts of a step in a waterfall lead to one level.
        let sum = source.value == "end" ? numbers[numbers.count - 1] : try input.finite(numbers.reduce(0, +), "the sum")
        // A mark that the place alone names still belongs to its segment.
        let part = source.part.flatMap { wanted[$0] ?? (rows.count == 1 ? first.values[$0] : nil) }?.stringValue
        func found(_ place: PlanValue, _ low: Double, _ high: Double, shift: Double = 0, horizontal: Bool = false) -> Found {
            Found(rows: rows.map(\.index), value: sum, place: first.values[source.place],
                  end: .init(place: place, shift: shift, part: part, low: low, high: high, isPoint: source.points), horizontal: horizontal)
        }
        if source.points {
            guard input.choice("orientation") != "vertical" else { throw ChartIssue(.unsupported, "a line that runs down takes no change arrows", path: path) }
            return found(.number(try first.number(source.place)), sum, sum)
        }
        for case .blocks(let blocks) in panel.layers {
            if let block = blocks.first(where: { $0.id == "row\(first.index)" }) { return found(.number((block.x1 + block.x2) / 2), min(block.y1, block.y2), max(block.y1, block.y2)) }
        }
        var bars: [Layer.Bar] = [], horizontal = false
        for case .bars(let own, let turned) in panel.layers { (bars, horizontal) = (bars + own, turned) }
        let name = try first.text(source.place)
        let own = bars.filter { bar in rows.contains { bar.id == "row\($0.index)" } }
        // A value of zero has no bar in some charts. The arrow then points to its place.
        let bounds = own.flatMap { [$0.start, $0.end] }, groups = bars.reduce(into: [String]()) { if let name = $1.dodge, !$0.contains(name) { $0.append(name) } }
        var shift = 0.0
        if let part = source.part, !source.stacks, let slot = groups.firstIndex(of: try first.text(part)) {
            shift = ((Double(slot) + 0.5) / Double(groups.count) - 0.5) * ChartPlan.groupSpan
        }
        return found(.category(name), bounds.min() ?? sum, bounds.max() ?? sum, shift: shift, horizontal: horizontal)
    }

    // MARK: The number

    private static func text(_ show: String, _ from: Found, _ to: Found, _ input: Input, _ path: String) throws -> String {
        let (a, b) = (from.value, to.value), format = input.format
        let unit = (input.context["unit"] ?? input.context["yUnit"])?.stringValue?.trimmingCharacters(in: .whitespaces) ?? ""
        func percent() throws -> String {
            guard a > 0 else { throw ChartIssue(.range, "a percentage needs a first value above zero; use absolute", path: "\(path)/show") }
            return try percentage(input.finite(b / a - 1, "the change"), format)
        }
        func absolute() throws -> String {
            let difference = try input.finite(b - a, "the difference"), number = difference == 0 ? "\u{B1}0" : format.grouped(format.signed(difference))
            // A difference between two percentages is no percentage of anything.
            return number + (["%", "percent", "Prozent"].contains(unit) ? "\u{A0}pp" : "")
        }
        switch show {
        case "absolute": return try absolute()
        case "both": return try "\(absolute()) (\(percent()))"
        case "annualGrowth":
            guard a > 0, b > 0 else { throw ChartIssue(.range, "annual growth needs two values above zero", path: "\(path)/show") }
            guard let start = from.place.flatMap(years), let end = to.place.flatMap(years) else {
                throw ChartIssue(.range, "annual growth needs years or dates at both ends", path: "\(path)/show")
            }
            guard end > start else { throw ChartIssue(.order, "annual growth runs from the earlier to the later mark", path: "\(path)/to") }
            return try percentage(input.finite(pow(b / a, 1 / (end - start)) - 1, "the growth"), format) + " p.a."
        default: return try percent()
        }
    }

    private static func percentage(_ share: Double, _ format: ChartNumberFormat) -> String {
        guard share != 0 else { return "\u{B1}0\u{A0}%" }
        // Ten percent and more need no decimals, and a small change must not read as none.
        let value = share * 100, size = abs(value)
        let digits = size >= 9.95 ? 0 : size >= 0.05 ? 1 : 2, scale = pow(10, Double(digits)), rounded = (value * scale).rounded() / scale
        if rounded == 0 { return (value < 0 ? ">\u{2212}" : "<+") + format.string(0.01) + "\u{A0}%" }
        return format.grouped(format.signed(rounded)) + "\u{A0}%"
    }

    /// A year, a month or a day as a point in time, in years.
    private static func years(_ value: JSONValue) -> Double? {
        if let number = value.numberValue { return number == number.rounded() && (1000...2999).contains(number) ? number : nil }
        guard let text = value.stringValue else { return nil }
        if text.utf8.count == 4, text.utf8.allSatisfy({ (48...57).contains($0) }), let year = Double(text), (1000...2999).contains(year) { return year }
        guard let date = CivilDate(text.utf8.count == 7 ? text + "-01" : text) else { return nil }
        // Twelfths keep a span between two equal days of the year whole.
        return Double(date.year) + (Double(date.month - 1) + Double(date.day - 1) / 31) / 12
    }
}

/// Where the arrows of a panel lie, in points.
public enum ChangeLayout {
    public struct Drawing: Hashable, Sendable {
        public let change: Change
        /// From the first mark to the neck of the head.
        public let line: [PlanPoint]
        /// Thin lines from the marks to an arrow that floats above them.
        public let guides: [LabelLayout.Segment]
        /// Tip, left and right corner.
        public let head: [PlanPoint]
        public let badge: PlanRect
    }

    /// `u` runs along the marks, `h` away from the start of the value axis.
    private struct Spot { var u: Double, h: Double }
    /// Something that an arrow above the marks must clear.
    private struct Obstacle { var from: Double, to: Double, top: Double }

    static let head = 8.0
    /// Of the line, in points.
    public static let width = 1.5
    private static let clearance = 8.0, stem = 12.0

    public static func drawings(_ finished: FinishedPanel, in t: PlotTransform, measure: ChartPlan.Measure) -> [Drawing] {
        guard let changes = finished.panel.changes, let first = changes.first else { return [] }
        let horizontal = first.horizontal, frame = t.frame
        func u(_ place: PlanValue, _ shift: Double) -> Double? {
            (horizontal ? t.y(place) : t.x(place)).map { $0 + shift * (horizontal ? t.unit.y : t.unit.x) }
        }
        func h(_ value: Double) -> Double { (horizontal ? t.x(.number(value)).map { $0 - frame.x } : t.y(.number(value)).map { frame.maxY - $0 }) ?? 0 }
        func page(_ s: Spot) -> PlanPoint { horizontal ? PlanPoint(frame.x + s.h, s.u) : PlanPoint(s.u, frame.maxY - s.h) }
        let bounds = horizontal ? (frame.y, frame.maxY) : (frame.x, frame.maxX)
        let marks = obstacles(finished, t, horizontal: horizontal, u: u, h: h, measure: measure)

        let numbers = ValueLineLayout.numbers(finished, t, measure: measure)
        let levels = (finished.panel.valueLines ?? []).map { h($0.value) }.sorted()

        // Several arrows at one mark start beside each other: the longer one on the outside, so that they do not cross.
        struct Leg { var change: Int, isStart: Bool, at: Double, other: Double }
        var legs: [Leg] = []
        for (i, change) in changes.enumerated() where change.position == .above {
            guard let a = u(change.from.place, change.from.shift), let b = u(change.to.place, change.to.shift) else { continue }
            legs += [Leg(change: i, isStart: true, at: a, other: b), Leg(change: i, isStart: false, at: b, other: a)]
        }
        func offset(_ i: Int, _ isStart: Bool) -> Double {
            guard let own = legs.first(where: { $0.change == i && $0.isStart == isStart }) else { return 0 }
            // From left to right: to the left the shortest first, to the right the longest first.
            let group = legs.filter { abs($0.at - own.at) < 0.5 }.sorted { a, b in
                let (left, right) = (a.other < a.at, b.other < b.at)
                return left != right ? left : a.other != b.other ? a.other > b.other : a.change < b.change
            }
            guard group.count > 1, let place = group.firstIndex(where: { $0.change == i && $0.isStart == isStart }) else { return 0 }
            let room = marks.filter { $0.from <= own.at && own.at <= $0.to }.map { $0.to - $0.from }.min() ?? 60
            return (Double(place) - Double(group.count - 1) / 2) * min(14, max(room, 12) * 0.8 / Double(group.count - 1))
        }

        var placed = marks, badges: [PlanRect] = [], out: [Int: Drawing] = [:]
        let order = changes.indices.sorted { i, j in
            func span(_ c: Change) -> Double { abs((u(c.from.place, c.from.shift) ?? 0) - (u(c.to.place, c.to.shift) ?? 0)) }
            // Arrows through the marks need no room, but their numbers do.
            if changes[i].position != changes[j].position { return changes[i].position == .middle }
            return abs(span(changes[i]) - span(changes[j])) > 0.5 ? span(changes[i]) < span(changes[j]) : i < j
        }
        for i in order {
            let change = changes[i], size = measure(change.text, .axisLabel), pill = (width: size.width + 14, height: size.height + 4)
            guard let a = u(change.from.place, change.from.shift), let b = u(change.to.place, change.to.shift) else { continue }
            /// The badge along the marks and away from them.
            let along = horizontal ? pill.height : pill.width, away = horizontal ? pill.width : pill.height
            func box(_ s: Spot) -> PlanRect {
                let p = page(s)
                return PlanRect(x: p.x - pill.width / 2, y: p.y - pill.height / 2, width: pill.width, height: pill.height)
            }
            func inside(_ u: Double) -> Double { along >= bounds.1 - bounds.0 ? (bounds.0 + bounds.1) / 2 : min(max(u, bounds.0 + along / 2), bounds.1 - along / 2) }
            var path: [Spot], guides: [(Spot, Spot)] = [], badge: Spot

            if change.position == .middle {
                func middle(_ end: Change.End, _ u: Double) -> Spot { Spot(u: u, h: (h(end.low) + h(end.high)) / 2) }
                let p = middle(change.from, a), q = middle(change.to, b)
                if change.form == .straight || abs(p.h - q.h) < 1 || abs(a - b) < 1 { path = [p, q] } else {
                    // Turns in the gap before the second mark.
                    let edge = change.to.isPoint ? 0 : marks.filter { $0.from <= b && b <= $0.to }.map { ($0.to - $0.from) / 2 }.min() ?? 0
                    let turn = change.to.isPoint ? b : b - (b > a ? 1 : -1) * min(abs(b - a) / 2, edge + 5)
                    path = change.to.isPoint ? [p, Spot(u: turn, h: p.h), q] : [p, Spot(u: turn, h: p.h), Spot(u: turn, h: q.h), q]
                }
                if change.from.isPoint { path = trimmed(path, start: 7, end: 7) }
                let pieces = zip(path, path.dropFirst()).map { ($0, $1) }
                let longest = pieces.max { hypot($0.0.u - $0.1.u, $0.0.h - $0.1.h) < hypot($1.0.u - $1.1.u, $1.0.h - $1.1.h) } ?? (p, q)
                // Nearest to the middle where the badge covers neither another badge nor a number.
                let spots = [0.5, 0.42, 0.58, 0.35, 0.65, 0.28, 0.72, 0.2, 0.8].map { Spot(u: longest.0.u + (longest.1.u - longest.0.u) * $0, h: longest.0.h + (longest.1.h - longest.0.h) * $0) }
                let costs = spots.map { ValueLineLayout.overlap(box($0), badges) * 4 + ValueLineLayout.overlap(box($0).grown(1), numbers) }
                badge = spots[costs.firstIndex(of: costs.min() ?? 0) ?? 0]
                badge.u = inside(badge.u)
            } else {
                let start = a + offset(i, true), end = b + offset(i, false), left = min(start, end), right = max(start, end)
                func top(_ end: Change.End, _ u: Double) -> Double {
                    let own = h(end.high) + (end.isPoint ? 7 : 3)
                    return end.isPoint ? own : (marks.filter { $0.from <= u && u <= $0.to }.map(\.top) + [own]).max() ?? own
                }
                let tops = (top(change.from, a), top(change.to, b))
                let middle = inside((start + end) / 2), between = placed.filter { $0.to >= left && $0.from <= right }
                let near = placed.filter { $0.to > middle - along / 2 - 3 && $0.from < middle + along / 2 + 3 }.map(\.top).max() ?? 0
                if change.form == .angled {
                    // On a short arrow the badge would hide the line, so it stands on top of it.
                    let onTop = right - left < along + 16
                    var level = max((between.map(\.top).max() ?? 0) + clearance, max(tops.0, tops.1) + stem)
                    level = max(level, onTop ? near : near + away / 2 + 4)
                    // Two lines at nearly the same height would read as one.
                    for line in levels where abs(level - line) < 8 { level = line + 8 }
                    path = [Spot(u: start, h: tops.0), Spot(u: start, h: level), Spot(u: end, h: level), Spot(u: end, h: tops.1)]
                    badge = Spot(u: middle, h: onTop ? level + away / 2 + 4 : level)
                    placed.append(Obstacle(from: left, to: right, top: level + 2))
                } else {
                    let slope = abs(end - start) < 0.01 ? 0 : (tops.1 - tops.0) / (end - start)
                    func line(_ u: Double) -> Double { tops.0 + slope * (min(max(u, left), right) - start) }
                    var lift = between.flatMap { o in [o.from, o.to].map { o.top + 5 - line($0) } }.max() ?? 0
                    lift = max(lift, near + away / 2 + 3 - line(middle), 0)
                    let p = Spot(u: start, h: tops.0 + lift), q = Spot(u: end, h: tops.1 + lift)
                    path = [p, q]
                    for (spot, top) in [(p, tops.0), (q, tops.1)] where spot.h - top > 10 { guides.append((Spot(u: spot.u, h: top), Spot(u: spot.u, h: spot.h - 3))) }
                    badge = Spot(u: middle, h: line(middle) + lift)
                    for step in 0..<8 {
                        let (x, y) = (left + (right - left) * Double(step) / 8, left + (right - left) * Double(step + 1) / 8)
                        placed.append(Obstacle(from: x, to: y, top: max(line(x), line(y)) + lift + 2))
                    }
                }
                placed.append(Obstacle(from: badge.u - along / 2, to: badge.u + along / 2, top: badge.h + away / 2))
            }
            badges.append(box(badge).grown(2))
            let points = path.map(page)
            guard points.count > 1, let arrow = ArrowGeometry(from: points[points.count - 2], to: points[points.count - 1], head: head, trim: 0) else { continue }
            out[i] = Drawing(change: change, line: points.dropLast() + [arrow.neck], guides: guides.map { .init(page($0.0), page($0.1)) },
                             head: [arrow.tip, arrow.left, arrow.right], badge: box(badge))
        }
        return changes.indices.compactMap { out[$0] }
    }

    /// Free room at the symbols of a line.
    private static func trimmed(_ path: [Spot], start: Double, end: Double) -> [Spot] {
        func moved(_ a: Spot, _ b: Spot, _ by: Double) -> Spot {
            let length = hypot(b.u - a.u, b.h - a.h)
            guard length > 0 else { return a }
            let share = min(by, length * 0.3) / length
            return Spot(u: a.u + (b.u - a.u) * share, h: a.h + (b.h - a.h) * share)
        }
        var path = path
        let last = path.count - 1
        (path[0], path[last]) = (moved(path[0], path[1], start), moved(path[last], path[last - 1], end))
        return path
    }

    /// Everything over the marks, with the numbers that stand on them.
    private static func obstacles(_ finished: FinishedPanel, _ t: PlotTransform, horizontal: Bool, u: (PlanValue, Double) -> Double?, h: (Double) -> Double,
                                  measure: ChartPlan.Measure) -> [Obstacle] {
        var out: [Obstacle] = []
        for layer in finished.panel.layers {
            switch layer {
            case .bars(let bars, _):
                for bar in bars {
                    guard let span = finished.panel.span(of: bar, in: t, horizontal: horizontal) else { continue }
                    out.append(Obstacle(from: span.from, to: span.to, top: h(max(bar.start, bar.end)) + 3))
                }
            case .blocks(let blocks):
                for block in blocks {
                    guard let a = u(.number(block.x1), 0), let b = u(.number(block.x2), 0) else { continue }
                    out.append(Obstacle(from: min(a, b) + 0.5, to: max(a, b) - 0.5, top: h(max(block.y1, block.y2)) + 3))
                }
            case .lines(let lines):
                for p in lines.flatMap(\.points) { if let x = u(.number(p.x), 0) { out.append(Obstacle(from: x - 1, to: x + 1, top: h(p.y) + 4)) } }
            case .labels(let labels):
                for label in labels where label.anchor == .above {
                    let size = measure(label.text, label.role)
                    guard !horizontal, let x = u(label.x, 0), case .number(let y) = label.y else { continue }
                    out.append(Obstacle(from: x - size.width / 2, to: x + size.width / 2, top: h(y) + label.distance + size.height))
                }
            default: continue
            }
        }
        for end in finished.values {
            let size = measure(end.text, .axisLabel)
            guard end.side == (horizontal ? .trailing : .above), let middle = u(horizontal ? end.y : end.x, end.shift), case .number(let value) = horizontal ? end.x : end.y else { continue }
            let half = (horizontal ? size.height : size.width) / 2
            out.append(Obstacle(from: middle - half, to: middle + half, top: h(value) + finished.markRadius + (horizontal ? ChartPlan.endGap + size.width + 4 : ChartPlan.endGap / 2 + size.height)))
        }
        return out
    }

    /// How far the arrows reach away from the start of the value axis, in points.
    fileprivate static func extent(_ finished: FinishedPanel, in t: PlotTransform, horizontal: Bool, measure: ChartPlan.Measure) -> Double {
        var most = 0.0
        for drawing in drawings(finished, in: t, measure: measure) {
            let badge = horizontal ? drawing.badge.maxX - t.frame.x : t.frame.maxY - drawing.badge.y
            let line = drawing.line.map { horizontal ? $0.x - t.frame.x : t.frame.maxY - $0.y }.max() ?? 0
            most = max(most, badge, line + 2)
        }
        return most
    }
}

extension FinishedPanel {
    /// Lengthens the value axis beyond its last tick until the arrows fit. `width` and `height` still include the names at the axes.
    mutating func makeRoomForChanges(width: Double, height: Double, beside: Double, measure: ChartPlan.Measure) {
        guard let horizontal = panel.changes?.first?.horizontal, case .number(let low, let high) = (horizontal ? panel.x : panel.y).scale, high > low else { return }
        let line = measure("0", .axisLabel).height, rows = (panel.y.hidden || panel.y.title.isEmpty ? 0 : line) + (panel.x.hidden || panel.x.title.isEmpty ? 0 : line) + (caption == nil ? 0 : line + 4)
        let frame = PlanRect(x: 0, y: 0, width: max(1, width - beside), height: max(1, height - rows - 2.5 * line)), length = horizontal ? frame.width : frame.height
        func with(_ upper: Double) -> FinishedPanel {
            var copy = self
            if horizontal { copy.panel.x.scale = .number(lower: low, upper: upper) } else { copy.panel.y.scale = .number(lower: low, upper: upper) }
            return copy
        }
        func fits(_ upper: Double) -> Bool {
            let copy = with(upper)
            return ChangeLayout.extent(copy, in: PlotTransform(panel: copy.panel, frame: frame), horizontal: horizontal, measure: measure) <= length
        }
        guard !fits(high) else { return }
        // The marks keep a third of the length at least.
        var (short, long) = (high, high + 2 * (high - low))
        for _ in 0..<16 {
            let middle = (short + long) / 2
            if fits(middle) { long = middle } else { short = middle }
        }
        self = with(long)
    }
}

extension ChartPlan {
    func adding(annotations: JSONValue?, valueBreak: JSONValue?, _ input: Input) throws -> ChartPlan {
        var panel = panels[0], items = items, diagnostics = diagnostics, sentences: [String] = []
        let read = try annotations.map { try Annotations.read($0, input, panel) } ?? .init()
        if !read.changes.isEmpty { panel.changes = read.changes }
        if !read.lines.isEmpty {
            panel.valueLines = read.lines
            panel.includeValueLines(numberFormat)
        }
        if let valueBreak {
            if let cut = try ValueBreaks.bounds(valueBreak, selector, panel, numberFormat) {
                panel = ValueBreaks.applied(cut, panel, numberFormat)
                let horizontal = panel.layers.contains { if case .bars(_, horizontal: true) = $0 { true } else { false } }
                items = items.map { item in
                    var item = item
                    if horizontal, case .number(let x) = item.x { item.x = .number(panel.valueBreak?.place(x) ?? x) }
                    if !horizontal, case .number(let y) = item.y { item.y = .number(panel.valueBreak?.place(y) ?? y) }
                    return item
                }
                sentences.append("The value axis leaves out the stretch from \(numberFormat.string(cut.from)) to \(numberFormat.string(cut.to)).")
            } else {
                diagnostics.append(ChartDiagnostic(kind: .convention, message: "no gap between the values is wide enough for a break"))
            }
        }
        sentences += read.sentences
        guard panel != panels[0] || diagnostics != self.diagnostics else { return self }
        return ChartPlan(selector: selector, family: family, sourceFrame: sourceFrame, panels: [panel] + panels.dropFirst(), panelColumns: panelColumns, legend: legend, colorScale: colorScale,
                         notes: notes, subject: subject, diagnostics: diagnostics, items: items, table: table, summary: ([summary] + sentences).joined(separator: " "), numberFormat: numberFormat)
    }
}
