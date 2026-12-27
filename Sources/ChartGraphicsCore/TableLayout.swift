// SPDX-License-Identifier: Apache-2.0
import Foundation

/// What a data table takes of a panel, in points. Every number stands in line with its mark, so the marks decide where the columns are.
public struct TableRoom: Hashable, Sendable {
    /// Beyond the plot. The leading side includes the texts of the y axis.
    public var leading = 0.0, trailing = 0.0, top = 0.0, bottom = 0.0
    /// The table below: names of the slots and of the lines, broken into lines of text. The table beside: names of its columns.
    var slotNames: [String] = [], lineNames: [String] = []
    /// Of the widest number at every slot below, of every column beside.
    var widths: [Double] = []
    /// Of the swatches, where a line has one.
    var swatch = 0.0
    /// Of the column with sums.
    var sum = 0.0
}

/// Whether a table fits a size. It is never made smaller, cut or drawn over anything else.
public struct TableFit: Hashable, Sendable {
    public var room: TableRoom?
    /// The size of the panel that the table needs. A side that is large enough keeps its length.
    public var neededWidth: Double, neededHeight: Double
    /// Also where only the height is too small.
    var roomInWidth: TableRoom?
}

/// Places the texts and lines of a data table.
public enum TableLayout {
    public struct Text: Hashable, Sendable {
        public enum Alignment: Hashable, Sendable { case leading, center, trailing }
        public var text: String
        public var frame: PlanRect
        public var alignment: Alignment
        public var role: TextRole
        /// The size relative to the role.
        public var scale: Double
        public var color: ColorRole
    }
    public struct Swatch: Hashable, Sendable {
        /// The entry in the legend.
        public var legend: Int
        public var center: PlanPoint
    }
    public struct Rule: Hashable, Sendable {
        public var from: PlanPoint, to: PlanPoint
        /// Between the parts and their sum.
        public var isStrong: Bool
    }
    public struct Drawing: Hashable, Sendable {
        public var texts: [Text] = [], swatches: [Swatch] = [], rules: [Rule] = []
    }

    /// Between the names of two slots, and between other columns.
    static let nameGap = 5.0, gap = 8.0, columnGap = 16.0, rowPadding = 3.0, swatchGap = 6.0
    /// Between the plot and the names below it.
    static let below = 7.0
    static let total = "Total"

    /// Names of slots and sums have the strong face of the title in the size of the other numbers.
    static func strong(_ text: String, _ measure: ChartPlan.Measure) -> (width: Double, height: Double, scale: Double) {
        let line = measure("0", .axisLabel).height, scale = line / max(1, measure("0", .chartTitle).height), size = measure(text, .chartTitle)
        return (size.width * scale, size.height * scale, scale)
    }
    static func width(of swatch: LegendEntry.Swatch) -> Double {
        switch swatch {
        case .fill: 14
        case .line: 24
        case .symbol: 9
        }
    }

    private static func swatch(_ line: DataTable.Line, _ legend: [LegendEntry]) -> Double {
        line.legend.map { legend.indices.contains($0) ? width(of: legend[$0].swatch) + swatchGap : 0 } ?? 0
    }

    // MARK: Room

    /// `axis` is the width of the texts beside the plot, `rows` the height that texts and titles outside the table take.
    static func fit(_ table: DataTable, _ panel: Panel, legend: [LegendEntry], width: Double, height: Double, axis: (Double) -> Double, rows: Double, measure: ChartPlan.Measure) -> TableFit {
        func room(_ width: Double) -> TableRoom? {
            table.isBeside ? beside(table, legend, width: width, axis: axis(width), measure: measure) : below(table, panel, legend, width: width, axis: axis(width), measure: measure)
        }
        var needed = width, found = room(width)
        while found == nil, needed < 8192 {
            needed = (needed * 1.04).rounded(.up)
            found = room(needed)
        }
        guard let found else { return TableFit(room: nil, neededWidth: .infinity, neededHeight: height) }
        // The marks keep a quarter of the height, and every row beside them a line of text.
        let line = measure("0", .axisLabel).height, least = max(table.isBeside ? Double(table.slots.count) * line * 1.1 : 0, 60)
        let taken = found.top + found.bottom + rows, high = max(taken + least, taken / 0.75).rounded(.up)
        return TableFit(room: needed == width && high <= height ? found : nil, neededWidth: needed, neededHeight: max(height, high), roomInWidth: needed == width ? found : nil)
    }

    private static func below(_ table: DataTable, _ panel: Panel, _ legend: [LegendEntry], width: Double, axis: Double, measure: ChartPlan.Measure) -> TableRoom? {
        var out = TableRoom()
        let line = measure("0", .axisLabel).height
        out.swatch = table.lines.map { swatch($0, legend) }.max() ?? 0
        func size(_ line: DataTable.Line, _ text: String) -> Double { line.isTotal ? strong(text, measure).width : measure(text, .axisLabel).width }
        var head = table.title.isEmpty ? 0 : measure(table.title, .axisLabel).width
        for line in table.lines {
            let limit = max(60, width * 0.28), (text, whole) = TextLines.broken(line.name, width: limit, most: 3, splitsWords: false) { size(line, $0) }
            guard whole else { return nil }
            out.lineNames.append(text)
            head = max(head, (line.legend == nil ? 0 : out.swatch) + (text.split(separator: "\n").map { size(line, String($0)) }.max() ?? 0))
        }
        let sums = table.lines.compactMap(\.sum)
        out.sum = sums.isEmpty ? 0 : max(strong(total, measure).width, sums.map { strong($0, measure).width }.max() ?? 0)
        let cells = table.slots.indices.map { slot in table.lines.map { size($0, $0.cells[slot]) }.max() ?? 0 }
        let isCategory = if case .category = panel.x.scale { true } else { false }

        // The room at both sides depends on the places of the outer columns, and those on the room.
        (out.leading, out.trailing) = (max(axis, head + gap), 0)
        for _ in 0..<24 {
            let plot = width - out.leading - out.trailing
            guard plot >= max(80, width * 0.35) else { return nil }
            let t = PlotTransform(panel: panel, frame: PlanRect(x: 0, y: 0, width: plot, height: 1)), places = table.slots.compactMap { t.x($0.place) }
            guard places.count == table.slots.count else { return nil }
            var widths: [Double] = []
            out.slotNames = []
            for i in places.indices {
                let steps = [i > 0 ? places[i] - places[i - 1] : nil, i + 1 < places.count ? places[i + 1] - places[i] : nil].compactMap { $0 }, band = (steps.min() ?? plot) - nameGap
                let (text, whole) = TextLines.broken(table.slots[i].name, width: max(1, band), most: 4, splitsWords: isCategory && band >= 56) { strong($0, measure).width }
                guard whole, cells[i] <= band - (gap - nameGap) || steps.isEmpty else { return nil }
                out.slotNames.append(text)
                widths.append(max(cells[i], text.split(separator: "\n").map { strong(String($0), measure).width }.max() ?? 0))
            }
            for i in places.indices.dropLast() where places[i + 1] - places[i] < (widths[i] + widths[i + 1]) / 2 + nameGap - 0.01 { return nil }
            let leading = max(axis, head + gap + (widths.first ?? 0) / 2 - (places.first ?? 0))
            let over = max(0, (places.last ?? 0) + (widths.last ?? 0) / 2 - plot), trailing = over + (out.sum == 0 ? 0 : columnGap + out.sum)
            if leading <= out.leading + 0.01, trailing <= out.trailing + 0.01 {
                out.widths = cells
                let lines = out.slotNames.map { $0.split(separator: "\n").count }.max() ?? 1
                out.bottom = below + Double(lines) * line + rowPadding + out.lineNames.map { rowHeight($0, line) }.reduce(0, +)
                return out
            }
            (out.leading, out.trailing) = (max(out.leading, leading), max(out.trailing, trailing))
        }
        return nil
    }

    private static func rowHeight(_ name: String, _ line: Double) -> Double { Double(max(1, name.split(separator: "\n").count)) * line + 2 * rowPadding }

    private static func beside(_ table: DataTable, _ legend: [LegendEntry], width: Double, axis: Double, measure: ChartPlan.Measure) -> TableRoom? {
        var out = TableRoom()
        let line = measure("0", .axisLabel).height
        out.leading = axis
        for column in table.lines {
            func size(_ text: String) -> Double { column.isTotal ? strong(text, measure).width : measure(text, .axisLabel).width }
            let own = max(column.cells.map(size).max() ?? 0, column.sum.map { strong($0, measure).width } ?? 0)
            // A long name makes its column wider rather than losing words.
            var name = column.name
            for limit in [76.0, 120, 180, 270] {
                let (text, whole) = TextLines.broken(column.name, width: max(own, limit), most: 3, splitsWords: false, measure: size)
                if whole { name = text; break }
            }
            out.lineNames.append(name)
            out.widths.append(max(own, (name.split(separator: "\n").map { size(String($0)) }.max() ?? 0) + swatch(column, legend)))
        }
        out.trailing = out.widths.reduce(0, +) + columnGap * Double(out.widths.count)
        guard width - out.leading - out.trailing >= max(100, width * 0.3) else { return nil }
        out.top = Double(out.lineNames.map { $0.split(separator: "\n").count }.max() ?? 1) * line + 2 * rowPadding
        if table.lines.contains(where: { $0.sum != nil }) { out.bottom = line + 4 * rowPadding }
        return out
    }

    // MARK: Drawing

    public static func drawing(_ finished: FinishedPanel, in t: PlotTransform, legend: [LegendEntry], measure: ChartPlan.Measure) -> Drawing {
        guard let table = finished.table, let room = finished.tableRoom else { return Drawing() }
        var out = Drawing()
        let frame = t.frame, line = measure("0", .axisLabel).height, left = frame.x - room.leading, right = frame.maxX + room.trailing
        func add(_ text: String, x: Double, y: Double, _ alignment: Text.Alignment, strong isStrong: Bool = false, color: ColorRole = .label) {
            guard !text.isEmpty else { return }
            let lines = text.split(separator: "\n").map(String.init), own = strong(lines[0], measure)
            let width = lines.map { isStrong ? strong($0, measure).width : measure($0, .axisLabel).width }.max() ?? 0, height = Double(lines.count) * line
            let start = switch alignment { case .leading: x; case .center: x - width / 2; case .trailing: x - width }
            out.texts.append(Text(text: text, frame: PlanRect(x: start, y: y - height / 2, width: width, height: height), alignment: alignment,
                                  role: isStrong ? .chartTitle : .axisLabel, scale: isStrong ? own.scale : 1, color: color))
        }
        func rule(_ y: Double, strong: Bool = false) { out.rules.append(Rule(from: PlanPoint(left, y), to: PlanPoint(right, y), isStrong: strong)) }

        if table.isBeside {
            var edge = frame.maxX
            for (i, column) in table.lines.enumerated() {
                edge += columnGap + room.widths[i]
                let texts = room.lineNames[i].split(separator: "\n").map(String.init), high = Double(texts.count) * line, bottom = frame.y - rowPadding
                add(room.lineNames[i], x: edge, y: bottom - high / 2, .trailing, strong: column.isTotal, color: column.isTotal ? .label : .muted)
                if let entry = column.legend, legend.indices.contains(entry) {
                    // In front of the first line of the name.
                    let name = texts.map { measure($0, .axisLabel).width }.max() ?? 0
                    out.swatches.append(Swatch(legend: entry, center: PlanPoint(edge - name - swatchGap - width(of: legend[entry].swatch) / 2, bottom - high + line / 2)))
                }
                for (slot, cell) in zip(table.slots, column.cells) {
                    guard let y = t.y(slot.place), y >= frame.y, y <= frame.maxY else { continue }
                    add(cell, x: edge, y: y, .trailing, strong: column.isTotal)
                }
                if let sum = column.sum { add(sum, x: edge, y: frame.maxY + room.bottom / 2, .trailing, strong: true) }
            }
            let places = table.slots.compactMap { t.y($0.place) }.filter { $0 >= frame.y && $0 <= frame.maxY }.sorted()
            rule(frame.y)
            for (a, b) in zip(places, places.dropFirst()) { rule((a + b) / 2) }
            rule(frame.maxY, strong: room.bottom > 0)
            if room.bottom > 0 { add(total, x: left, y: frame.maxY + room.bottom / 2, .leading, strong: true) }
            return out
        }

        let lines = Double(room.slotNames.map { $0.split(separator: "\n").count }.max() ?? 1)
        var top = frame.maxY + below
        add(table.title, x: left, y: top + line / 2, .leading, color: .muted)
        let shown = table.slots.indices.filter { i in t.x(table.slots[i].place).map { $0 >= frame.x - 0.5 && $0 <= frame.maxX + 0.5 } ?? false }
        for i in shown {
            guard let x = t.x(table.slots[i].place) else { continue }
            add(room.slotNames[i], x: x, y: top + Double(room.slotNames[i].split(separator: "\n").count) * line / 2, .center, strong: true)
        }
        if room.sum > 0 { add(total, x: right, y: top + line / 2, .trailing, strong: true) }
        top += lines * line + rowPadding
        for (row, name) in zip(table.lines, room.lineNames) {
            rule(top, strong: row.isTotal)
            let height = rowHeight(name, line), y = top + height / 2
            if let entry = row.legend, legend.indices.contains(entry) {
                out.swatches.append(Swatch(legend: entry, center: PlanPoint(left + (room.swatch - swatchGap) / 2, y)))
            }
            add(name, x: left + (row.legend == nil ? 0 : room.swatch), y: y, .leading, strong: row.isTotal)
            for i in shown {
                guard let x = t.x(table.slots[i].place) else { continue }
                // Numbers end at one edge, and the widest of them stands in the middle under its mark.
                add(row.cells[i], x: x + room.widths[i] / 2, y: y, .trailing, strong: row.isTotal)
            }
            if let sum = row.sum { add(sum, x: right, y: y, .trailing, strong: true) }
            top += height
        }
        return out
    }
}
