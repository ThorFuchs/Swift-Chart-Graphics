// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore

/// Divides the frame of a panel between its plot and the texts of its axes, from the measured size of every text.
///
/// From top to bottom: the caption, the title of the y axis, the plot, the labels of the x axis and its title. Names of the y axis
/// stand on the left, and its numbers where the look wants them. No label of an axis covers another one: numbers leave some out, names take more lines, stand upright or
/// end with an ellipsis.
struct AxisLayout {
    enum Anchor { case left, center, right }
    /// Lines of one text. `top` is the upper edge of the first line.
    struct Text {
        var string: String, role: TextRole, color: ColorRole
        var x: Double, top: Double
        var anchor: Anchor
        /// In parts of the size of the role.
        var scale = 1.0
        /// Turned by 90 degrees clockwise. `x` is then the middle of the line and `top` its beginning.
        var isUpright = false
    }

    private(set) var plot: PlanRect
    /// Whether the numbers of the y axis stand on the right.
    let isOnRight: Bool
    private(set) var texts: [Text] = []
    /// The grid from edge to edge of the plot.
    private(set) var grid: [(from: PlanPoint, to: PlanPoint)] = []
    /// Fainter lines between them.
    private(set) var minorGrid: [(from: PlanPoint, to: PlanPoint)] = []

    /// Between two rows of text, and between neighbouring labels.
    private static let spacing = 4.0, apart = 6.0
    /// The part of the frame that names beside or upright names below the plot may take.
    private static let most = 0.35

    init(_ finished: FinishedPanel, in frame: PlanRect, refines: Bool, look: SceneLook, measure: ChartPlan.Measure) {
        let panel = finished.panel, x = panel.x, y = panel.y
        let below = look.below
        isOnRight = if case .number = y.scale { look.isNative && !y.hidden && finished.tableRoom == nil } else { false }
        func height(_ role: TextRole) -> Double { measure("0", role).height }
        func labels(_ axis: Axis) -> [(at: PlanValue, text: String)] {
            if axis.hidden { return [] }
            if case .category(let names) = axis.scale { return names.map { (.category($0), $0) } }
            return axis.ticks.map { (.number($0.value), $0.label) }
        }
        func color(_ axis: Axis) -> ColorRole { look.isNative || refines && (axis.isQuantitative || axis.isTime) ? .muted : .label }
        func hasTitle(_ axis: Axis) -> Bool { !axis.hidden && !axis.title.isEmpty }
        let titles: ColorRole = refines ? .muted : .label
        var texts: [Text] = []

        // Above the plot.
        var top = frame.y
        if let caption = finished.caption {
            texts.append(Text(string: caption, role: .axisLabel, color: titles, x: frame.x, top: top, anchor: .left))
            top += measure(caption, .axisLabel).height + Self.spacing
        }
        if hasTitle(y) {
            texts.append(Text(string: y.title, role: y.role, color: titles, x: isOnRight ? frame.maxX : frame.x, top: top, anchor: isOnRight ? .right : .left))
            top += height(y.role) + Self.spacing
        }
        let rows = labels(y), line = height(y.role)
        // The highest and the lowest number stand half beyond the plot.
        if case .number = y.scale, !rows.isEmpty { top += top > frame.y ? max(0, line / 2 + 1 - Self.spacing) : line / 2 }

        // Beside the plot.
        let widest = rows.isEmpty ? 0 : (rows.map { measure($0.text, y.role).width }.max() ?? 0) + 1
        // A name may break or end early. A number that lost a digit would be another number.
        let limit = if case .category = y.scale { min(frame.width * Self.most, widest) } else { widest }
        let side = rows.isEmpty ? 0 : limit + look.beside
        var left = isOnRight ? 0 : side, right = isOnRight ? side : 0

        // Below the plot. The height of the labels depends on its width only.
        let columns = labels(x), title = hasTitle(x) ? height(x.role) + Self.spacing : 0
        func label(_ text: String) -> String { finished.lines[text] ?? text }
        let widths = columns.map { measure(label($0.text), x.role).width }
        if case .number(let a, let b) = x.scale, b > a, let first = columns.first, let last = columns.last,
           case .number(let low) = first.at, case .number(let high) = last.at {
            // Numbers at the ends may reach beyond the plot, as far as the frame goes.
            let width = frame.width - left - right
            left += max(0, widths[0] / 2 - (low - a) / (b - a) * width - left)
            right += max(0, widths[widths.count - 1] / 2 - (b - high) / (b - a) * width - right)
        }
        // Every number of a data table stands in line with its mark, so the table says where the plot ends.
        if let room = finished.tableRoom { (left, right) = (max(left, room.leading), max(right, room.trailing)) }
        let width = max(1, frame.width - left - right)
        var arrangement = AxisLabelLayout.horizontal
        if refines, let thinned = AxisLabelLayout.thinned(x, widths: widths, plotWidth: width) {
            arrangement = thinned
        } else if finished.lines.isEmpty {
            arrangement = .choose(x, widths: widths, plotWidth: width, gap: Self.apart)
        }
        let isUpright = arrangement == .vertical
        // Upright names get smaller, down to three quarters, before they leave some out. Their marks still say the names.
        let band = width / Double(max(1, columns.count)), needed = height(x.role) * 0.8
        let small = isUpright ? min(1, max(0.75, band / needed)) : 1, step = isUpright ? max(1, Int((needed * small / band - 0.001).rounded(.up))) : 1
        let longest = isUpright ? min((widths.max() ?? 0) * small, frame.height * Self.most) : 0
        var bottom = title
        if !columns.isEmpty {
            bottom += below + (isUpright ? longest : columns.map { measure(label($0.text), x.role).height }.max() ?? 0)
        } else if case .number = y.scale, !rows.isEmpty {
            bottom += line / 2
        }

        if let room = finished.tableRoom {
            bottom = max(bottom, room.bottom)
            top += room.top
        }

        // Whole points keep the lines of the grid sharp.
        let origin = PlanPoint((frame.x + left).rounded(.up), top.rounded(.up))
        plot = PlanRect(x: origin.x, y: origin.y, width: max(1, (frame.maxX - right).rounded(.down) - origin.x), height: max(1, (frame.maxY - bottom).rounded(.down) - origin.y))
        let t = PlotTransform(panel: panel, frame: plot)

        for (i, column) in columns.enumerated() {
            if case .thinned(let n) = arrangement, i % n != 0 { continue }
            if i % step != 0 { continue }
            guard let place = t.x(column.at) else { continue }
            let string = isUpright ? Self.shortened(column.text, to: longest) { measure($0, x.role).width * small } : label(column.text)
            texts.append(Text(string: string, role: x.role, color: color(x), x: place, top: plot.maxY + below, anchor: isUpright ? .left : .center, scale: small, isUpright: isUpright))
        }
        if hasTitle(x) {
            // In the middle of the plot, as far as the frame has room for it.
            let half = measure(x.title, x.role).width / 2, middle = max(frame.x + half, min(frame.maxX - half, plot.x + plot.width / 2))
            texts.append(Text(string: x.title, role: x.role, color: titles, x: middle, top: frame.maxY - height(x.role), anchor: .center))
        }
        let edge = isOnRight ? plot.maxX + look.beside : plot.x - look.beside
        switch y.scale {
        case .number:
            // From the lowest number on, those that would touch the last one are left out. Their grid stays.
            var last = Double.infinity
            for row in rows.sorted(by: { (t.y($0.at) ?? 0) > (t.y($1.at) ?? 0) }) {
                guard let place = t.y(row.at), last - place >= line * 0.9 else { continue }
                last = place
                texts.append(Text(string: row.text, role: y.role, color: color(y), x: edge, top: place - line / 2, anchor: isOnRight ? .left : .right))
            }
        case .category:
            let room = plot.height / Double(max(1, rows.count))
            func broken(_ scale: Double) -> [(text: String, isWhole: Bool)] {
                let most = refines ? min(4, max(1, Int((room - 2) / (line * scale)))) : 2
                return rows.map { row in
                    let text = TextLines.broken(row.text, width: limit, most: most) { measure($0, y.role).width * scale }.text
                    return (text, !text.hasSuffix("…") || row.text.hasSuffix("…"))
                }
            }
            // All names get smaller together where that saves some of them from an ellipsis. Below three quarters of the size
            // nobody could read them.
            var scale = refines ? min(1, max(0.75, room / line)) : 1, names = broken(scale)
            if refines {
                for smaller in stride(from: 0.95, through: 0.75, by: -0.05) where smaller < scale && names.contains(where: { !$0.isWhole }) {
                    let others = broken(smaller)
                    if others.count(where: \.isWhole) > names.count(where: \.isWhole) { (scale, names) = (smaller, others) }
                }
            }
            for (row, name) in zip(rows, names) {
                guard let place = t.y(row.at) else { continue }
                texts.append(Text(string: name.text, role: y.role, color: color(y), x: edge, top: place - measure(name.text, y.role).height * scale / 2, anchor: .right, scale: scale))
            }
        }

        if x.grid, !x.hidden { for tick in x.ticks { if let at = t.x(.number(tick.value)) { grid.append((PlanPoint(at, plot.y), PlanPoint(at, plot.maxY))) } } }
        if y.grid, !y.hidden {
            let end = finished.gridEnd.flatMap { t.x(.number($0)) }.map { min($0, plot.maxX) } ?? plot.maxX
            for tick in y.ticks { if let at = t.y(.number(tick.value)) { grid.append((PlanPoint(plot.x, at), PlanPoint(end, at))) } }
        }
        for value in finished.minorGrid {
            if x.grid, !x.hidden, let at = t.x(.number(value)) { minorGrid.append((PlanPoint(at, plot.y), PlanPoint(at, plot.maxY))) }
            if y.grid, !y.hidden, let at = t.y(.number(value)) { minorGrid.append((PlanPoint(plot.x, at), PlanPoint(plot.maxX, at))) }
        }
        self.texts = texts
    }

    /// The beginning of a text that fits, with an ellipsis.
    static func shortened(_ text: String, to width: Double, measure: (String) -> Double) -> String {
        guard measure(text) > width + 0.01 else { return text }
        var kept = text
        while !kept.isEmpty {
            kept.removeLast()
            while kept.last?.isWhitespace == true { kept.removeLast() }
            if measure(kept + "…") <= width { return kept + "…" }
        }
        return "…"
    }
}
