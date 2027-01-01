// SPDX-License-Identifier: Apache-2.0

/// Where the value of a bar stands. The end is the side away from zero: the top of a column, the right side of a bar, and for a
/// negative value the opposite.
///
/// A bar that is too short for its number inside gets it behind its end. Where a number is wider than its bar, all numbers stand
/// behind the ends, and where that has no room either, the axis says the values.
public enum ValuePlacement: String, Hashable, Sendable, Codable, CaseIterable {
    case outsideEnd, insideEnd, center, insideStart
    case hidden = "none"
}

/// How many lines the grid of the values has.
public enum GridDensity: String, Hashable, Sendable, Codable, CaseIterable {
    /// No lines. The axis keeps its numbers, unless the values stand at the bars or are hidden as well.
    case hidden = "none"
    /// One to three steps.
    case coarse
    /// About five steps.
    case normal
    /// Every step has a fainter line in its middle.
    case fine
    /// Every step has fainter lines for its four or five parts.
    case ultraFine
}

extension ChartFinish {
    /// Whether numbers stand at the marks, where they have room.
    package var writesValues: Bool { values.map { $0 != .hidden } ?? (valueLabels == .whenReadable) }
    /// Whether the numbers were asked for, and not only left to the finish.
    var insistsOnValues: Bool { values != nil && values != .hidden }
    /// Whether the grid stays beside the numbers at the marks or in a data table.
    var insistsOnGrid: Bool { grid != nil && grid != .hidden }
}

extension Axis {
    private var step: Double? {
        guard ticks.count >= 2, case let step = ticks[1].value - ticks[0].value, step > 0 else { return nil }
        return zip(ticks, ticks.dropFirst()).allSatisfy { abs($1.value - $0.value - step) < step * 1e-6 } ? step : nil
    }

    /// The axis with fewer steps. Its length stays, so the bars keep theirs.
    mutating func makeCoarse(_ format: ChartNumberFormat) {
        // An axis that writes other texts than its numbers stays as it is.
        guard step != nil, case .number(let low, let high) = scale, ticks.allSatisfy({ format.exact($0.value) == $0.label }) else { return }
        // An axis to both sides may have room for zero only.
        let nice = (2...4).lazy.map { Ticks.nice(low, high, count: $0, format: format, extend: false).ticks }.first { $0.count >= 2 }
        if let nice, nice.count < ticks.count { ticks = nice }
    }

    /// The places of the fainter lines between the ticks.
    func minorLines(_ density: GridDensity?) -> [Double] {
        guard grid, !hidden, let step, case .number(let low, let high) = scale, density == .fine || density == .ultraFine else { return [] }
        // A step begins with 1, 2 or 5, and so do its parts, as far as two parts allow it.
        let leading = step / pow10(step), parts = density == .fine ? 2 : abs(leading - 2) < 1e-6 ? 4 : 5
        return ticks.indices.flatMap { i in (1..<parts).map { ticks[i].value + step * Double($0) / Double(parts) } }.filter { $0 > low && $0 < high }
    }

    /// The power of ten at or below a positive number.
    private func pow10(_ value: Double) -> Double {
        var power = 1.0
        while power * 10 <= value * (1 + 1e-9) { power *= 10 }
        while power > value * (1 + 1e-9) { power /= 10 }
        return power
    }
}

extension FinishedPanel {
    /// The axis of the bars, or nil where the panel has other marks.
    private var valueAxis: WritableKeyPath<Panel, Axis>? {
        var horizontal: Bool?
        for case .bars(_, let turned) in panel.layers { horizontal = turned }
        return horizontal.map { $0 ? \.x : \.y }
    }

    mutating func coarsenGrid(_ finish: ChartFinish, _ format: ChartNumberFormat) {
        // The steps of a cut axis lead to its cut.
        guard finish.grid == .coarse, panel.valueBreak == nil, let axis = valueAxis else { return }
        panel[keyPath: axis].makeCoarse(format)
    }

    /// After the numbers at the marks have found their places.
    mutating func finishGrid(_ finish: ChartFinish) {
        guard let density = finish.grid, let path = valueAxis else { return }
        if density == .hidden {
            panel[keyPath: path].grid = false
            if finish.values == .hidden, !panel[keyPath: path].hidden {
                panel[keyPath: path].hidden = true
                if !panel[keyPath: path].title.isEmpty { caption = panel[keyPath: path].title }
            }
        } else if !panel[keyPath: path].hidden {
            panel[keyPath: path].grid = true
            minorGrid = panel[keyPath: path].minorLines(density)
        }
    }
}

/// Places the numbers of bars where a style wants them.
struct ValueRoom {
    struct Item {
        /// The value, and the lengths of its text along and across the bar in points.
        var value: Double, long: Double, wide: Double
        /// The width of its bar in points.
        var thick: Double
        /// A cut bar has its sign in the way, and some bars have no colour for a text.
        var canHold: Bool
    }
    private(set) var isInside: [Bool]
    private(set) var lower: Double, upper: Double

    /// `length` is the length of the axis in points, and the axis reaches from `low` to `high` at least.
    init(_ items: [Item], _ wanted: ValuePlacement, low: Double, high: Double, length: Double) {
        let fits = wanted != .outsideEnd && items.allSatisfy { $0.wide <= $0.thick }
        (lower, upper, isInside) = (low, high, items.map { _ in false })
        // The room behind the ends makes the bars shorter, and shorter bars need it more often.
        for _ in 0..<12 {
            let unit = (upper - lower) / max(1, length)
            isInside = items.map { item in fits && item.canHold && item.value != 0 && abs(item.value) / unit >= item.long + ChartPlan.endGap + 4 }
            (lower, upper) = (low, high)
            for (item, inside) in zip(items, isInside) where !inside {
                let room = (item.long + ChartPlan.endGap) * unit
                if item.value < 0 { lower = min(lower, item.value - room) } else { upper = max(upper, item.value + room) }
            }
        }
    }
}
