// SPDX-License-Identifier: Apache-2.0
import Foundation

extension Planner {
    static let tolerance = 1e-6

    static func near(_ a: Double, _ b: Double, scale: Double = 1) -> Bool { abs(a - b) <= tolerance * max(1, abs(scale)) }

    static func category(_ name: String) -> PlanValue { .category(name) }
    static func at(_ x: Double) -> PlanValue { .number(x) }

    // MARK: Stacks

    struct Part { let row: Row; let index: Int; let start: Double; let end: Double }

    /// Stacks nonnegative parts upward and negative parts downward from zero, in declared order.
    static func stack(_ input: Input, _ rows: [Row], order: [String: Int], by field: String, value: String = "value",
                      normalized: Bool = false) throws -> [Part] {
        let sorted = try rows.map { (row: $0, index: order[try $0.text(field)] ?? 0, value: try $0.number(value)) }
            .sorted { $0.index < $1.index }
        var total = 1.0
        if normalized {
            total = try input.finite(sorted.reduce(0) { $0 + $1.value }, "the total")
            guard total > 0, let first = sorted.first else {
                throw rows[0].issue(.sum, "shares need a positive total", value)
            }
            guard sorted.allSatisfy({ $0.value >= 0 }) else { throw first.row.issue(.range, "shares need nonnegative parts", value) }
        }
        var up = 0.0, down = 0.0
        return try sorted.map { part in
            let v = part.value / total
            let start = v < 0 ? down : up
            let end = try input.finite(start + v, "the stacked total")
            if v < 0 { down = end } else { up = end }
            return Part(row: part.row, index: part.index, start: start, end: end)
        }
    }

    static func percentAxis(_ title: String, grid: Bool, format: ChartNumberFormat) -> Axis {
        Axis(title, .number(lower: 0, upper: 1), ticks: [0, 0.25, 0.5, 0.75, 1].map { Tick($0, format.string($0 * 100) + " %") }, grid: grid)
    }

    static func bar(_ part: Part, category: String, width: Extent = .ratio(0.7), opacity: Double = 1) -> Layer.Bar {
        Layer.Bar(id: "row\(part.row.index)", category: category, start: part.start, end: part.end,
                  paint: Paint(.categorical(part.index), opacity: opacity), width: width, key: Builder.key(part.index))
    }

    static func zeroRule(_ direction: Layer.Rule.Direction = .horizontal, at value: Double = 0) -> Layer {
        .rules([Layer.Rule(direction: direction, at: at(value), paint: Paint(.muted))])
    }

    static func reference(_ direction: Layer.Rule.Direction, at value: Double) -> Layer {
        .rules([Layer.Rule(direction: direction, at: at(value), paint: Paint(.label), stroke: .dashed)])
    }

    // MARK: Curves

    static func points(_ rows: [Row], _ x: String, _ y: String) throws -> [PlanPoint] {
        try rows.map { PlanPoint(try $0.number(x), try $0.number(y)) }
    }

    /// Holds each value until the next coordinate.
    static func steps(_ points: [PlanPoint]) -> [PlanPoint] {
        guard let first = points.first else { return [] }
        return zip(points, points.dropFirst()).reduce(into: [first]) { out, pair in
            out.append(PlanPoint(pair.1.x, pair.0.y))
            out.append(pair.1)
        }
    }

    static func band(_ points: [PlanPoint], base: Double = 0) -> [Layer.Area.Sample] {
        points.map { .init(x: $0.x, low: min(base, $0.y), high: max(base, $0.y)) }
    }

    static func markers(_ points: [PlanPoint], id: String, radius: Double = 2.5, symbol: PlanSymbol = .circle, role: ColorRole = .area) -> [Layer.Point] {
        points.enumerated().map { Layer.Point(id: "\(id)#\($0)", x: at($1.x), y: at($1.y), radius: radius, symbol: symbol, paint: Paint(role)) }
    }

    /// One coordinate spans no area.
    static func needsTwo(_ rows: [Row], _ what: String) throws {
        guard rows.count >= 2 else {
            throw rows[0].issue(.incomplete, "\(what) needs at least two coordinates")
        }
    }

    // MARK: Grids

    /// Reports absent cells and paints them with the theme's "no data" colour.
    static func absentCells(_ b: inout Builder, _ gaps: [(String, String)]) {
        guard !gaps.isEmpty else { return }
        b.diagnose(.missing, gaps.map { "\($0.0) · \($0.1)" }, "no value supplied, drawn as no data")
        b.legend.append(LegendEntry(label: "No data", paint: Paint(.missing), swatch: .fill))
        b.add(.cells(gaps.map { Layer.Cell(id: "gap:\($0.0)|\($0.1)", x: category($0.1), y: category($0.0), paint: Paint(.missing)) }))
    }

    /// Common edges of consecutive equal-width bins.
    static func bins(_ rows: [Row], _ low: String, _ high: String, equalWidth: Bool = true, contiguous: Bool = true) throws -> [(Double, Double)] {
        var out: [(Double, Double)] = []
        for row in rows {
            let bin = (try row.number(low), try row.number(high))
            guard bin.0 < bin.1 else { throw row.issue(.range, "\(low) must be below \(high)", high) }
            if let last = out.last {
                if bin == last { continue }
                guard bin.0 >= last.1 || near(bin.0, last.1, scale: last.1) else {
                    throw row.issue(.order, "bins must be sorted and must not overlap", low)
                }
                if contiguous, !near(bin.0, last.1, scale: last.1) { throw row.issue(.order, "bins must be contiguous", low) }
                if equalWidth, !near(bin.1 - bin.0, last.1 - last.0, scale: last.1) {
                    throw row.issue(.range, "bins must have equal widths", high)
                }
            }
            out.append(bin)
        }
        return out
    }

    /// Every group must use the same bins.
    static func commonBins(_ input: Input, _ groups: [(name: String, rows: [Row])]) throws -> [(Double, Double)] {
        guard let first = groups.first else { return [] }
        let reference = try bins(first.rows, "lo", "hi")
        guard reference.count == first.rows.count else { throw first.rows[0].issue(.duplicate, "a bin occurs twice in one group", "lo") }
        for group in groups.dropFirst() {
            let other = try bins(group.rows, "lo", "hi")
            guard other.count == group.rows.count else { throw group.rows[0].issue(.duplicate, "a bin occurs twice in one group", "lo") }
            guard other.count == reference.count, zip(other, reference).allSatisfy({ $0 == $1 }) else {
                throw group.rows[0].issue(.incomplete, "every group needs the same bin boundaries", "lo")
            }
        }
        return reference
    }

    static func block(_ id: String, _ bin: (Double, Double), _ low: Double, _ high: Double, _ paint: Paint, key: String? = nil) -> Layer.Block {
        Layer.Block(id: id, x1: bin.0, x2: bin.1, y1: low, y2: high, paint: paint, key: key)
    }

    // MARK: Positions

    static func coincident(_ b: inout Builder, _ points: [PlanPoint], in group: String? = nil) {
        let hidden = points.count - Set(points).count
        guard hidden > 0 else { return }
        let place = group.map { "\($0): " } ?? ""
        b.diagnose(.coincident, "\(place)\(hidden) observation\(hidden == 1 ? " shares" : "s share") the position of another observation")
    }

    static func level(_ input: Input) throws -> String {
        // Some contracts leave the level open.
        guard input.context["level"] != nil else { return "\(try input.text("interval")) interval" }
        let level = try input.number("level")
        guard level > 0, level < 1 else { throw input.declaration("level", "the level is a fraction between 0 and 1") }
        return "\(input.format.string(level * 100)) % \(try input.text("interval")) interval"
    }

    static func referenceNote(_ input: Input) -> String {
        input.context["reference"]?.numberValue.map { "; reference \(input.format.string($0))" } ?? ""
    }

    static func symbolRadius(_ value: Double, _ largest: Double, _ limit: Double) -> Double {
        largest > 0 ? limit * (value / largest).squareRoot() : 0
    }
}
