// SPDX-License-Identifier: Apache-2.0

/// What the refined finish changes in gauges, symbols, units and parts of a whole.
extension ChartPlan {
    /// The part of the whole of every entry in the legend, for a ring and a waffle. They leave half of the width free
    /// for names with numbers.
    public var legendShares: [Double] {
        guard panels.count == 1 else { return [] }
        if panels[0].layers.count == 1, case .sectors(let sectors) = panels[0].layers[0] {
            return legend.map { entry in sectors.filter { $0.paint.role == entry.paint.role }.reduce(0) { $0 + $1.end - $1.start } }
        }
        guard selector == "keyed-measures/unit/waffle-composition" else { return [] }
        let cells = panels[0].blocks
        return legend.map { entry in Double(cells.filter { $0.paint.role == entry.paint.role }.count) / Double(max(1, cells.count)) }
    }

    /// The number of seats stands behind the name of its group.
    func countSeats(_ legend: [LegendEntry]) -> [LegendEntry] {
        guard selector == "keyed-measures/seat-layout/semicircular-seat-map" else { return legend }
        let seats = panels.flatMap(\.layers).flatMap { if case .shapes(let shapes) = $0 { shapes } else { [Layer.Shape]() } }
        return legend.map { entry in
            var entry = entry
            entry.label += " \(seats.filter { $0.fill?.role == entry.paint.role }.count)"
            return entry
        }
    }

    func fitMeasures(_ out: inout FinishedPanel, width: Double, height: Double, beside: Double, measure: Measure) {
        switch selector {
        case "keyed-measures/gauge/bounded-value-gauge": enlargeNumber(&out, width: width, height: height, measure: measure)
        case "keyed-measures/unit/isotype-unit": gatherSymbols(&out, width: width, height: height, beside: beside, measure: measure)
        case "keyed-measures/unit-subset/count-proportion-unit-strip": growDots(&out.panel, width: width, height: height, line: measure("0", .axisLabel).height)
        case "keyed-measures/marimekko/marimekko": 
            let below = nameColumns(&out, width: width - beside, whole: width, height: height, measure: measure)
            labelFields(&out, width: width, height: height - below, measure: measure)
        case "indexed-series/funnel/stage-funnel-comparison", "indexed-series/funnel/ordered-stage-funnel": moveWideLabels(&out.panel, width: width - beside, measure: measure)
        default: break
        }
    }

    /// One large number, its quiet unit below, and the name in the gap of the arc.
    private func enlargeNumber(_ out: inout FinishedPanel, width: Double, height: Double, measure: Measure) {
        let unit = PlotTransform(panel: out.panel, frame: PlanRect(x: 0, y: 0, width: width, height: height)).unit
        let side = min(unit.x, unit.y)
        guard side > 0 else { return }
        out.panel.layers = out.panel.layers.map { layer in
            guard case .labels(var labels) = layer, let number = labels.firstIndex(where: { $0.role == .chartTitle }), labels.count > number + 2 else { return layer }
            for i in labels.indices where i != number + 1 && i != number + 2 { labels[i].text = numberFormat.grouped(labels[i].text) }
            let size = measure(labels[number].text, .chartTitle), below = measure(labels[number + 1].text, labels[number + 1].role)
            let scale = max(1, min(3.5, 1.25 * side / max(1, size.width), 0.42 * side / size.height)), high = size.height * scale
            labels[number].scale = scale
            labels[number].fit = PlanPoint(1.4, 0.6)
            // Lines of text may touch, but not cover each other.
            let middle = 0.1, distance = ((high + below.height) / 2) / side
            labels[number].y = .number(middle)
            labels[number + 1].y = .number(middle - distance)
            labels[number + 1].paint = Paint(.muted)
            let name = labels[number + 2], (text, whole) = TextLines.broken(name.text, width: 0.95 * side, most: 2, splitsWords: false) { measure($0, name.role).width }
            let lines = text.split(separator: "\n").map { measure(String($0), name.role).width }
            if whole, lines.allSatisfy({ $0 <= 0.95 * side }), Double(lines.count) * measure("0", name.role).height <= 0.4 * side {
                (labels[number + 2].text, labels[number + 2].y, labels[number + 2].fit) = (text, .number(-0.64), PlanPoint(0.96, 0.45))
            } else {
                labels[number + 2].y = .number(min(-0.3, middle - distance - below.height * 1.1 / side))
            }
            return .labels(labels)
        }
    }

    /// Larger symbols stand close together, and the amount stands behind them instead of on an axis.
    private func gatherSymbols(_ out: inout FinishedPanel, width: Double, height: Double, beside: Double, measure: Measure) {
        guard case .number(let low, let most) = out.panel.x.scale, case .category(let names) = out.panel.y.scale, most > low,
              let category = table.columns.firstIndex(of: "category"), let value = table.columns.firstIndex(of: "value") else { return }
        let points = out.panel.layers.flatMap { if case .points(let points) = $0 { points } else { [Layer.Point]() } }
        let texts = Dictionary(table.rows.map { ($0[category], numberFormat.grouped($0[value])) }) { first, _ in first }
        let sizes = names.map { measure(texts[$0] ?? "", .axisLabel) }, line = sizes.map(\.height).max() ?? 0
        let room = (sizes.map(\.width).max() ?? 0) + Self.endGap + 4, plot = width - beside, row = (height - 2 * line) / Double(max(1, names.count))
        guard plot > 2 * room, row >= line * 0.95 else { return }
        // A size that the request asks for stays.
        let radius = points.first?.radius ?? 0, usual = min(6.75, 225 / most)
        let grown = abs(radius - usual) < 0.01 ? max(min(radius, 0.42 * (plot - room) / most), min(13, row * 0.36, 0.42 * (plot - room) / most)) : radius
        let slot = min((plot - room) / most, grown * 2.5)
        out.panel.x.scale = .number(lower: 0, upper: plot / slot)
        out.caption = out.panel.x.title.isEmpty ? nil : out.panel.x.title
        (out.panel.x.hidden, out.panel.x.grid) = (true, false)
        out.panel.layers = out.panel.layers.map { layer in
            guard case .points(let points) = layer else { return layer }
            return .points(points.map { var point = $0; point.radius = grown; return point })
        }
        out.values = names.compactMap { name in
            guard let text = texts[name] else { return nil }
            return .init(text: text, x: .number(Double(points.filter { $0.y == .category(name) }.count)), y: .category(name), side: .trailing)
        }
    }

    /// Dots as large as their cells allow.
    private func growDots(_ panel: inout Panel, width: Double, height: Double, line: Double) {
        guard case .number(_, let total) = panel.x.scale, total > 0 else { return }
        // Two lines of names stand below.
        let plot = height - 2 * line
        for i in panel.layers.indices {
            guard case .points(let points) = panel.layers[i], points.count > 1 else { continue }
            func step(_ values: [PlanValue]) -> Double {
                let sorted = Set(values.compactMap { if case .number(let v) = $0 { v } else { nil } }).sorted()
                return zip(sorted, sorted.dropFirst()).map { $1 - $0 }.filter { $0 > 1e-9 }.min() ?? .infinity
            }
            let room = min(step(points.map(\.x)) * width / total, step(points.map(\.y)) * plot)
            guard room.isFinite else { continue }
            let radius = max(min(points[0].radius, room * 0.45), min(8, room * 0.34))
            panel.layers[i] = .points(points.map { var point = $0; point.radius = radius; return point })
        }
    }

    /// A text that is wider than its stage stands beside it.
    private func moveWideLabels(_ panel: inout Panel, width: Double, measure: Measure) {
        guard case .number(let low, let high) = panel.x.scale, high > low else { return }
        let blocks = panel.blocks, outlines = panel.layers.flatMap { if case .shapes(let shapes) = $0 { shapes } else { [Layer.Shape]() } }.filter { $0.stroke == .dashed }
        panel.layers = panel.layers.map { layer in
            guard case .labels(let labels) = layer else { return layer }
            return .labels(labels.enumerated().map { i, label in
                guard label.anchor == .center, case .number(let y) = label.y, let block = blocks.first(where: { $0.y1 < y && y < $0.y2 }),
                      measure(label.text, label.role).width + 8 > (block.x2 - block.x1) / (high - low) * width else { return label }
                let corners: [Double] = i < outlines.count ? outlines[i].steps.compactMap { if case .line(let p) = $0 { p.x } else { nil } } : []
                let outline = corners.max() ?? 0
                var label = label
                (label.x, label.anchor, label.distance, label.paint) = (.number(max(block.x2, outline)), .trailing, 6, Paint(.label))
                return label
            })
        }
    }

    /// The names of concentric rings stand in the rings, just after their beginning. `false` if one of them does not fit.
    func nameRings(_ out: inout FinishedPanel, width: Double, height: Double, measure: Measure) -> Bool {
        guard selector == "keyed-measures/composition/concentric-ring-composition", let column = table.columns.firstIndex(of: "ring") else { return false }
        // A line stays free for the text above the plot.
        let line = measure("0", .axisLabel).height, half = min(width, height - line) / 2, gap = 8.0
        var labels: [Layer.Label] = []
        for case .sectors(let sectors) in out.panel.layers {
            guard let first = sectors.min(by: { $0.start < $1.start }), let row = Int(first.id.drop { !$0.isNumber }), table.rows.indices.contains(row) else { return false }
            let text = table.rows[row][column], size = measure(text, .axisLabel), middle = (first.inner + first.outer) / 2 * half
            let right = gap + size.width + 4, below = middle - size.height / 2, above = middle + size.height / 2
            guard below > first.inner * half, (right * right + above * above).squareRoot() < first.outer * half,
                  first.end >= 0.25 || { let edge = Geometry.polar(first.end * 360, 1); return right * edge.y < below * edge.x }() else { return false }
            labels.append(.init(text: text, x: .number(0.5), y: .number(0.5 + middle / (2 * half)), paint: Paint(.contrast(on: first.paint.role)), anchor: .trailing, distance: gap, movable: false))
        }
        guard !labels.isEmpty else { return false }
        out.panel.layers.append(.labels(labels))
        return true
    }

    /// The names of columns stay upright. If they do not fit in one line, the share stands below the name, and a column that is
    /// too narrow for its name gets a number that a footnote explains. Returns the height that this takes besides the first line.
    private func nameColumns(_ out: inout FinishedPanel, width: Double, whole: Double, height: Double, measure: Measure) -> Double {
        let ticks = out.panel.x.ticks, role = out.panel.x.role, gap = 6.0
        let columns = ticks.map { tick in out.panel.blocks.first { $0.x1 < tick.value && tick.value < $0.x2 }.map { ($0.x2 - $0.x1) * width } ?? 0 }
        func wide(_ text: String) -> Double { text.split(separator: "\n").map { measure(String($0), role).width }.max() ?? 0 }
        guard zip(ticks, columns).contains(where: { wide($0.label) + gap > $1 }) else { return 0 }
        // The share is the last word but the sign.
        let names: [String?] = zip(ticks, columns).map { tick, column in
            let words = tick.label.split(separator: " ").map(String.init)
            let (name, complete) = TextLines.broken(words.dropLast(2).joined(separator: " "), width: column - gap, most: 2, splitsWords: false) { measure($0, role).width }
            let text = name + "\n" + words.suffix(2).joined(separator: " ")
            return complete && !name.isEmpty && wide(text) + gap <= column ? text : nil
        }
        // A number stands under its own column. Neighbours without room for one each share a range such as 4–7). The bracket tells a reference from a value.
        var numbered = names.map { $0 == nil }, shared = zip(names, columns).map { $0 == nil && $1 < wide("0)") + 2 }
        var items: [(first: Int, last: Int, text: String, middle: Double)] = []
        while true {
            items = []
            var number = 0
            for i in ticks.indices {
                if numbered[i] { number += 1 }
                if let item = items.last, shared[i], shared[i - 1] {
                    let start = item.text.prefix(while: \.isNumber), left = ticks[item.first].value * width - columns[item.first] / 2
                    items[items.count - 1] = (item.first, i, "\(start)\u{2013}\(number))", (left + ticks[i].value * width + columns[i] / 2) / 2)
                } else {
                    items.append((i, i, numbered[i] ? "\(number))" : names[i] ?? "", ticks[i].value * width))
                }
            }
            guard let (a, b) = zip(items, items.dropFirst()).first(where: { $1.middle - $0.middle < (wide($0.text) + wide($1.text)) / 2 + 3 }) else { break }
            if !numbered[a.last] || !numbered[b.first] {
                for i in [a.last, b.first] where !numbered[i] { numbered[i] = true }
            } else {
                for i in a.first...b.last { shared[i] = true }
            }
        }
        let lines = Dictionary(items.map { (ticks[$0.first].label, $0.text) }) { first, _ in first }
        let notes = ticks.indices.filter { numbered[$0] }.enumerated().map { "\($0 + 1))\u{00a0}" + ticks[$1].label.replacing(" ", with: "\u{00a0}") }
        let line = measure("0", role).height, footnote = TextLines.broken(notes.joined(separator: "\u{2003} "), width: whole, most: .max, splitsWords: false) { measure($0, .axisLabel).width }.text
        let more = Double((lines.values.map { $0.split(separator: "\n").count }.max() ?? 1) - 1) * line, below = footnote.isEmpty ? 0 : Double(footnote.split(separator: "\n").count) * measure("0", .axisLabel).height + 4
        // A very small plot keeps the turned names.
        guard more + below <= height * 0.45 else { return 0 }
        out.panel.x.ticks = items.map { Tick($0.middle / width, ticks[$0.first].label) }
        out.lines = lines
        out.footnote = footnote.isEmpty ? nil : footnote
        return more + below
    }

    /// Shares stand inside their fields when every field has room for its number. Then the axis is not needed.
    private func labelFields(_ out: inout FinishedPanel, width: Double, height: Double, measure: Measure) {
        let line = measure("0 %", .axisLabel).height, plot = height - 2 * line
        var values: [FinishedPanel.End] = []
        for block in out.panel.blocks {
            let text = numberFormat.exact(((block.y2 - block.y1) * 100).rounded()) + " %", size = measure(text, .axisLabel)
            guard size.width + 6 <= (block.x2 - block.x1) * width, size.height <= (block.y2 - block.y1) * plot else { return }
            values.append(.init(text: text, x: .number((block.x1 + block.x2) / 2), y: .number((block.y1 + block.y2) / 2), side: .center, role: .contrast(on: block.paint.role)))
        }
        out.values = values
        out.caption = out.panel.y.title.isEmpty ? nil : out.panel.y.title
        (out.panel.y.hidden, out.panel.y.grid) = (true, false)
    }
}

extension Panel {
    fileprivate var blocks: [Layer.Block] { layers.flatMap { if case .blocks(let blocks) = $0 { blocks } else { [Layer.Block]() } } }
}
