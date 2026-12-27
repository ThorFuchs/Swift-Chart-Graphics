// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Charts with a second scale or a second measure below: combined series, Pareto, grouped bubbles and prices.
extension Planner {
    static let cg18: [String: Recipe] = [
        "indexed-series/bar/combined-period-series": combined,
        "keyed-measures/bar/pareto-column": pareto,
        "multivariate-observations/scatter/grouped-area-bubble": { input in
            let limit = try input.points("maximumRadius"), unit = try input.text("sizeUnit")
            let sizes = try input.rows.map { try $0.number("size") }, largest = sizes.max() ?? 0
            var b = Builder(input, .series)
            let slots = b.series(try input.names("group"), legend: input.flag("showLegend"), as: .fill, opacity: bubbleOpacity)
            b.note("Area shows \(unit); the largest circle is \(b.text(largest))")
            b.subject = "Circle area: \(unit), largest \(b.text(largest))"
            try scatterPanel(&b, input, grid: input.flag("grid"), room: 0.05)
            // Large circles first, so that small ones stay visible.
            let order = zip(input.rows, sizes).sorted { ($1.1, $0.0.index) < ($0.1, $1.0.index) }.filter { $0.1 > 0 }
            b.add(.points(try order.map { row, size in
                let slot = slots[try row.text("group")] ?? 0
                return Layer.Point(id: "row\(row.index)", x: at(try row.number("x")), y: at(try row.number("y")), radius: symbolRadius(size, largest, limit),
                                   paint: Paint(.categorical(slot), opacity: bubbleOpacity), outlined: true, key: Builder.key(slot))
            }))
            b.add(.labels(try order.compactMap { row, size in
                guard let name = row.values["name"]?.stringValue else { return nil }
                return Layer.Label(text: name, x: at(try row.number("x")), y: at(try row.number("y")), anchor: .trailing, distance: symbolRadius(size, largest, limit) + 3)
            }))
            let zeros = sizes.filter { $0 == 0 }.count
            if zeros > 0 { b.diagnose(.invisible, "\(zeros) observation\(zeros == 1 ? " has" : "s have") size zero and no circle") }
            return b.done()
        },
        "indexed-series/financial/high-low-close": { input in
            let order = try sessions(input)
            var b = Builder(input, .interval)
            b.panel(x: b.categories("", order), y: try prices(b))
            try addPrices(&b, order)
            for row in try inOrder(input, order) { b.item(row, x: category(try row.text("period")), y: at(try row.number("close"))) }
            return b.done()
        },
        "indexed-series/financial/price-with-volume": { input in
            let order = try sessions(input)
            var b = Builder(input, .interval)
            var axis = try prices(b)
            guard case .number(let low, let high) = axis.scale else { return b.done() }
            // The amounts stand in a strip of their own below the lowest price, on the scale at the right.
            let volume = try b.values(try input.text("volumeUnit"), try input.rows.map { try $0.number("volume") }, zero: true, grid: false, count: 2)
            guard case .number(_, let most) = volume.scale else { return b.done() }
            let strip = SecondScale(zero: low - (high - low) * 0.42, unit: (high - low) * 0.3 / most)
            axis.scale = .number(lower: strip.zero, upper: high)
            b.panel(x: b.categories("", order), y: axis, trailing: strip.axis(volume, on: axis))
            let inset = try input.points("candleWidthInset")
            b.add(.bars(try input.rows.map { row in
                Layer.Bar(id: "row\(row.index)", category: try row.text("period"), start: strip.zero, end: strip.place(try row.number("volume")),
                          paint: Paint(.muted, opacity: 0.5), width: .inset(inset), standsOnStart: true)
            }, horizontal: false))
            b.add(zeroRule(at: strip.zero))
            try addPrices(&b, order)
            for row in try inOrder(input, order) { b.item(row, x: category(try row.text("period")), y: at(try row.number("close"))) }
            return b.done()
        },
    ]

    private static let bubbleOpacity = 0.6

    /// A scale beside the first one. Its marks are placed in units of the first one.
    struct SecondScale {
        /// Where its zero lies on the first scale, and how much of the first scale one unit takes.
        var zero: Double, unit: Double
        func place(_ value: Double) -> Double { zero + value * unit }
        /// The axis with its own numbers at their places on the first scale.
        func axis(_ own: Axis, on first: Axis) -> Axis {
            var out = own
            out.scale = first.scale
            out.ticks = own.ticks.map { Tick(place($0.value), $0.label) }
            return out
        }
    }

    // MARK: Prices

    private static func sessions(_ input: Input) throws -> [String] {
        try input.unique("period")
        let order = try input.list("sessionOrder")
        try input.covers(order, "sessionOrder", field: "period")
        let opened = input.rows.filter { $0.optional("open") != nil }.count
        if opened > 0, let row = input.rows.first(where: { $0.optional("open") == nil }) {
            throw row.issue(.incomplete, "every row has an opening price, or none has", "open")
        }
        for row in input.rows {
            let body = [try row.number("close"), row.optional("open")].compactMap(\.self)
            guard try row.number("high") >= (body.max() ?? 0) else { throw row.issue(.range, "high must reach open and close", "high") }
            guard try row.number("low") <= (body.min() ?? 0) else { throw row.issue(.range, "low must reach open and close", "low") }
        }
        return order
    }

    private static func inOrder(_ input: Input, _ order: [String]) throws -> [Row] {
        let rows = Dictionary(uniqueKeysWithValues: try input.rows.map { (try $0.text("period"), $0) })
        return order.compactMap { rows[$0] }
    }

    private static func prices(_ b: Builder) throws -> Axis {
        try b.values(try b.input.text("unit"), try b.input.rows.flatMap { [try $0.number("low"), try $0.number("high")] })
    }

    private static func addPrices(_ b: inout Builder, _ order: [String]) throws {
        if b.input.rows.contains(where: { $0.optional("open") != nil }) { return try addCandles(&b, inset: try b.input.points("candleWidthInset")) }
        b.add(.rules(try b.input.rows.map {
            Layer.Rule(direction: .vertical, at: category(try $0.text("period")), from: try $0.number("low"), to: try $0.number("high"), paint: Paint(.area), stroke: Stroke(width: 1.75))
        }))
        // A tick to the right, a third of a period long.
        b.add(.shapes(try inOrder(b.input, order).enumerated().map { place, row in
            let close = try row.number("close")
            return Layer.Shape(id: "row\(row.index)", steps: Geometry.polyline([PlanPoint(Double(place), close), PlanPoint(Double(place) + 0.33, close)]),
                               line: Paint(.area), stroke: Stroke(width: 1.75))
        }))
        b.note("The tick marks the closing price")
    }

    /// The line from the lowest to the highest price and the body from the opening to the closing one, with the legend.
    static func addCandles(_ b: inout Builder, inset: Double) throws {
        b.legend = [LegendEntry(label: "Close above open", paint: Paint(.categorical(0)), swatch: .fill, key: "+"), LegendEntry(label: "Close below open", paint: Paint(.categorical(2)), swatch: .fill, key: "\u{2212}")]
        b.add(.rules(try b.input.rows.map { Layer.Rule(direction: .vertical, at: category(try $0.text("period")), from: try $0.number("low"), to: try $0.number("high"), paint: Paint(.label)) }))
        for row in b.input.rows {
            let name = try row.text("period"), open = try row.number("open"), close = try row.number("close")
            if open == close {
                b.add(.cells([Layer.Cell(id: "row\(row.index)", x: category(name), y: at(close), width: .inset(inset), height: .points(2), paint: Paint(.label))]))
            } else {
                b.add(.bars([Layer.Bar(id: "row\(row.index)", category: name, start: min(open, close), end: max(open, close), paint: Paint(.categorical(close > open ? 0 : 2)), width: .inset(inset), key: close > open ? "+" : "\u{2212}")], horizontal: false))
            }
        }
    }

    // MARK: Pareto

    private static let pareto: Recipe = { input in
        try input.unique("category")
        let rest = input.context["restCategory"]?.stringValue ?? input.others?.label
        if let rest, try !input.names("category").contains(rest) { throw input.declaration("restCategory", "'\(rest)' has no row") }
        let sorted = try input.rows.map { (row: $0, name: try $0.text("category"), value: try $0.number("value")) }.sorted { a, b in
            if (a.name == rest) != (b.name == rest) { return b.name == rest }
            return a.value != b.value ? a.value > b.value : a.row.index < b.row.index
        }
        let total = try input.finite(sorted.reduce(0) { $0 + $1.value }, "the total")
        guard total > 0 else { throw input.rows[0].issue(.sum, "shares need a positive total", "value") }
        var sum = 0.0
        // The last share is the whole, whatever rounding left.
        let sums = sorted.indices.map { i in sum += sorted[i].value; return i == sorted.count - 1 ? total : min(total, sum) }
        let unit = try input.text("unit"), share = try input.setting("reference"), marked = input.flag("showReference")
        let few = (sums.firstIndex { $0 / total >= share - 1e-9 } ?? sums.count - 1) + 1

        var b = Builder(input, .categorical)
        // Both scales end at the total, so the line begins at the top of the first column.
        let left = Axis(unit, .number(lower: 0, upper: total), ticks: Ticks.nice(0, total, format: input.format, extend: false).ticks)
        func percent(_ part: Double) -> String { input.format.string((part * 1000).rounded() / 10) + " %" }
        var parts = [0, 0.2, 0.4, 0.6, 0.8, 1]
        if marked { parts = (parts.filter { abs($0 - share) >= 0.06 || $0 == share } + (parts.contains(share) ? [] : [share])).sorted() }
        b.panel(x: b.categories("", sorted.map(\.name)), y: left,
                trailing: Axis("", left.scale, ticks: parts.map { Tick($0 * total, percent($0)) }))
        if input.flag("showLegend") {
            b.legend = [LegendEntry(label: unit, paint: Paint(.categorical(0)), swatch: .fill), LegendEntry(label: "Cumulative share", paint: Paint(.categorical(1)), swatch: .line(.theme))]
        }
        b.add(.bars(sorted.enumerated().filter { $1.value > 0 }.map { i, part in
            Layer.Bar(id: "row\(part.row.index)", category: part.name, start: 0, end: part.value, paint: Paint(.categorical(0), opacity: marked && i >= few ? 0.4 : 1))
        }, horizontal: false))
        b.add(zeroRule())
        if marked { b.add(reference(.horizontal, at: share * total)) }
        let line = sums.enumerated().map { PlanPoint(Double($0), $1) }
        b.add(.lines([Layer.Line(id: "cumulative", points: line, paint: Paint(.categorical(1)))]))
        b.add(.points(markers(line, id: "cumulative", role: .categorical(1))))
        if marked { b.subject = "\(few) of \(sorted.count) categories make up \(percent(sums[few - 1] / total))" }
        b.note("The line adds up the shares of the total of \(b.text(total)) \(unit)")
        if let subject = b.subject { b.note(subject) }
        b.diagnose(.invisible, sorted.filter { $0.value == 0 }.map(\.name), "zero has no column")
        for (part, end) in zip(sorted, sums) { b.item(part.row, x: category(part.name), y: at(part.value), extra: "cumulative share \(percent(end / total))") }
        return b.done()
    }

    // MARK: Combined series

    private struct Member {
        enum Mark: String { case column, line, area }
        let name: String, mark: Mark, right: Bool, slot: Int
        /// By the place of the period.
        var values: [Int: (row: Row, value: Double)] = [:]
    }

    private static let combined: Recipe = { input in
        let periods = try input.list("periodOrder")
        try input.covers(periods, "periodOrder", field: "period")
        try input.unique("period", "series")
        let members = try members(input, periods)
        let sides = [false, true].map { side in members.filter { $0.right == side } }
        guard !sides[0].isEmpty else { throw input.declaration("series", "at least one series is read on the left scale") }
        guard sides[1].isEmpty == (input.context["rightUnit"] == nil) else {
            throw input.declaration("rightUnit", sides[1].isEmpty ? "no series is read on the right scale" : "a series is read on the right scale, so it needs a unit")
        }
        let columns = members.filter { $0.mark == .column }, stacks = input.choice("columns") == "stacked"
        guard !stacks || Set(columns.map(\.right)).count < 2 else { throw input.declaration("series", "stacked columns share one scale") }

        // Where every column begins and ends, on its own scale.
        var spans: [(member: Member, row: Row, place: Int, start: Double, end: Double)] = [], up: [Int: Double] = [:], down: [Int: Double] = [:]
        for member in columns {
            for (place, entry) in member.values.sorted(by: { $0.key < $1.key }) {
                let start = !stacks ? 0 : entry.value < 0 ? down[place] ?? 0 : up[place] ?? 0
                let end = try input.finite(start + entry.value, "the stacked total")
                if stacks { if entry.value < 0 { down[place] = end } else { up[place] = end } }
                spans.append((member, entry.row, place, start, end))
            }
        }
        let needs = try zip(sides, ["leftAxis", "rightAxis"]).filter { !$0.0.isEmpty }.map { side, name in
            let fits = input.choice(name) == "data"
            guard !fits || side.allSatisfy({ $0.mark == .line }) else {
                throw ChartIssue(.unsupported, "columns and areas need a scale from zero", path: "/parameters/\(name)")
            }
            let ends = spans.filter { $0.member.right == side[0].right }.map(\.end) + side.filter { $0.mark != .column }.flatMap { $0.values.values.map(\.value) }
            return TwinTicks.Need(low: ends.min() ?? 0, high: ends.max() ?? 0, fits: fits)
        }

        var b = Builder(input, .series)
        b.note("Equal widths stand for \(try input.text("periodMeaning")), not for elapsed time")
        func axis(_ title: String, _ scale: TwinTicks.Scale, grid: Bool) -> Axis {
            Axis(title, .number(lower: scale.lower, upper: scale.upper), ticks: scale.values.map { Tick($0, input.format.exact($0)) }, grid: grid)
        }
        let scales = TwinTicks.scales(needs), left = axis(try input.text("leftUnit"), scales[0], grid: input.flag("grid"))
        var second: SecondScale?, trailing: Axis?
        if scales.count > 1 {
            let unit = scales[0].step / scales[1].step, own = SecondScale(zero: scales[0].lower - scales[1].lower * unit, unit: unit)
            (second, trailing) = (own, own.axis(axis(try input.text("rightUnit"), scales[1], grid: false), on: left))
            b.note("The two scales are independent; where marks of different scales meet means nothing")
        }
        func place(_ member: Member, _ value: Double) -> Double { member.right ? second?.place(value) ?? value : value }
        b.panel(x: b.categories("", periods), y: left, trailing: trailing)
        if input.flag("showLegend") {
            b.legend = members.map { member in
                LegendEntry(label: member.right ? "\(member.name) (right)" : member.name, paint: Paint(.categorical(member.slot), opacity: member.mark == .area ? 0.3 : 1),
                            swatch: member.mark == .line ? .line(.categorical(member.slot)) : .fill, key: member.mark == .line ? nil : Builder.key(member.slot))
            }
        }

        /// Runs without a gap, as points on the first scale.
        func runs(_ member: Member) -> [[PlanPoint]] {
            member.values.sorted { $0.key < $1.key }.reduce(into: [[PlanPoint]]()) { out, entry in
                let point = PlanPoint(Double(entry.key), place(member, entry.value.value))
                if out.last?.last?.x == point.x - 1 { out[out.count - 1].append(point) } else { out.append([point]) }
            }
        }
        func name(_ member: Member, _ run: Int) -> String { run == 0 ? member.name : "\(member.name)#\(run)" }
        // Zero lies at the same height on both scales wherever an area or a column needs it.
        for member in members where member.mark == .area {
            b.add(.areas(runs(member).enumerated().filter { $1.count > 1 }.map { run, points in
                Layer.Area(id: name(member, run), samples: band(points), paint: Paint(.categorical(member.slot), opacity: 0.3), key: Builder.key(member.slot))
            }))
        }
        b.add(.bars(spans.filter { $0.start != $0.end }.map { span in
            Layer.Bar(id: "row\(span.row.index)", category: periods[span.place], start: place(span.member, span.start), end: place(span.member, span.end),
                      paint: Paint(.categorical(span.member.slot)), dodge: stacks || columns.count < 2 ? nil : span.member.name, key: Builder.key(span.member.slot))
        }, horizontal: false))
        if members.contains(where: { $0.mark != .line }) || scales[0].values.contains(0) && scales[0].lower < 0 { b.add(zeroRule()) }
        for member in members where member.mark != .column {
            let own = runs(member)
            b.add(.lines(own.enumerated().filter { $1.count > 1 }.map { run, points in
                Layer.Line(id: name(member, run), points: points, paint: Paint(.categorical(member.slot)), stroke: member.mark == .line ? .categorical(member.slot) : .theme)
            }))
            b.add(.points(markers(own.flatMap(\.self), id: member.name, symbol: member.mark == .line ? .categorical(member.slot) : .circle, role: .categorical(member.slot))))
        }

        b.diagnose(.invisible, spans.filter { $0.start == $0.end }.map { "\($0.member.name) · \(periods[$0.place])" }, "zero has no column")
        b.diagnose(.missing, members.flatMap { member in periods.indices.filter { member.values[$0] == nil }.map { "\(member.name) · \(periods[$0])" } }, "no value supplied")
        for member in members {
            for (place, entry) in member.values.sorted(by: { $0.key < $1.key }) {
                let end = spans.first { $0.row.index == entry.row.index }?.end ?? entry.value
                b.item(entry.row, x: category(periods[place]), y: at(member.right ? second?.place(end) ?? end : end), extra: trailing == nil ? nil : member.right ? "right scale" : "left scale")
            }
        }
        return b.done()
    }

    private static func members(_ input: Input, _ periods: [String]) throws -> [Member] {
        let list = input.context["series"]?.arrayValue ?? [], names = list.compactMap { $0["name"]?.stringValue }
        guard Set(names).count == names.count else { throw input.declaration("series", "a series is listed once") }
        try input.covers(names, "series", field: "series")
        let place = Dictionary(uniqueKeysWithValues: periods.enumerated().map { ($1, $0) })
        var out = list.enumerated().map { slot, entry in
            Member(name: names[slot], mark: Member.Mark(rawValue: entry["mark"]?.stringValue ?? "") ?? .column, right: entry["axis"]?.stringValue == "right", slot: slot)
        }
        let slots = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($1, $0) })
        for row in input.rows {
            guard let value = row.optional("value"), let slot = slots[try row.text("series")], let period = place[try row.text("period")] else { continue }
            out[slot].values[period] = (row, value)
        }
        for member in out {
            guard member.values.count >= (member.mark == .column ? 1 : 2) else {
                throw ChartIssue(.incomplete, member.mark == .column ? "'\(member.name)' has no value" : "'\(member.name)' needs at least two values", path: "/data", identity: member.name)
            }
        }
        return out
    }
}

/// Round numbers for one scale or two, with as many steps on both, so that every line of the grid belongs to a tick on each side.
enum TwinTicks {
    struct Need {
        var low: Double, high: Double
        /// Starts near the values instead of at zero.
        var fits: Bool
    }
    struct Scale: Equatable {
        /// The first tick is this many steps from zero.
        var first: Int, count: Int, step: Double
        var lower: Double { value(0) }
        var upper: Double { value(count) }
        var values: [Double] { (0...count).map(value) }
        /// Without the rest that binary fractions leave.
        private func value(_ i: Int) -> Double {
            let exact = Double(first + i) * step
            return exact == 0 ? 0 : Double(String(format: "%.12g", exact)) ?? exact
        }
    }

    /// Scales from zero have it at the same height.
    static func scales(_ needs: [Need]) -> [Scale] {
        let below = needs.contains { !$0.fits && $0.low < 0 }, above = needs.contains { !$0.fits && $0.high > 0 } || !below
        var best: (scales: [Scale], cost: Double)?
        for count in 4...7 {
            for under in below ? (above ? Array(1..<count) : [count]) : [0] {
                let scales = needs.map { need in
                    need.fits ? fitted(need, count) : Scale(first: -under, count: count, step: step(atLeast: max(need.high / Double(max(1, count - under)), -need.low / Double(max(1, under)))))
                }
                // What stays empty on every scale. Of equals the one with fewer lines wins.
                let cost = zip(scales, needs).reduce(0) { $0 + 1 - ($1.1.high - min($1.1.low, $1.1.fits ? $1.1.low : 0)) / ($1.0.upper - $1.0.lower) }
                if cost < (best?.cost ?? .infinity) - 1e-9 { best = (scales, cost) }
            }
        }
        return best?.scales ?? []
    }

    private static func fitted(_ need: Need, _ count: Int) -> Scale {
        // One value alone gets a scale around it.
        var size = step(atLeast: need.high > need.low ? (need.high - need.low) / Double(count) : max(abs(need.high), 1) / 10)
        while true {
            let first = (need.low / size + 1e-9).rounded(.down)
            if (first + Double(count)) * size >= need.high - size * 1e-9 { return Scale(first: Int(first), count: count, step: size) }
            size = step(atLeast: size * 1.01)
        }
    }

    /// The next of 1, 2, 2.5 and 5 times a power of ten. 2.5 itself would make halves of whole numbers.
    static func step(atLeast size: Double) -> Double {
        guard size > 0, size.isFinite else { return 1 }
        let power = pow(10, log10(size).rounded(.down))
        for factor in [1, 2, 2.5, 5, 10] where factor * power >= size * (1 - 1e-9) && !(factor == 2.5 && power == 1) { return factor * power }
        return 10 * power
    }
}
