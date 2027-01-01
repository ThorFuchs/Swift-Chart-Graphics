// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore

/// Divides the frame of a panel between its plot and the texts of its axes, from the measured size of every text.
///
/// From top to bottom: the caption, the title of the y axis, the plot, the labels of the x axis and its title. Names of the y axis
/// stand on the left, and its numbers where the look wants them, unless the names of series are there. No label of an axis covers
/// another one: numbers leave some out, names take more lines, stand upright or end with an ellipsis. A second scale has its numbers on the right, and then those of the y axis stand on the left.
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
    /// How far labels over the highest marks reach beyond the plot.
    private(set) var above = 0.0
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
        let edges = Self.radiiAtEdges(panel), beside = look.beside + edges.right, leading = look.beside + edges.left, below = look.below + edges.bottom
        isOnRight = if case .number = y.scale { look.isNative && !y.hidden && y.isQuantitative && finished.tableRoom == nil && finished.names.isEmpty && panel.trailing == nil } else { false }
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
        if let axis = panel.trailing, !axis.title.isEmpty {
            // In one line with the other title where both have room.
            let isBeside = hasTitle(y) && measure(y.title, y.role).width + measure(axis.title, axis.role).width + 2 * Self.apart <= frame.width
            texts.append(Text(string: axis.title, role: axis.role, color: titles, x: frame.maxX, top: isBeside ? texts[texts.count - 1].top : top, anchor: .right))
            if !isBeside { top += height(axis.role) + Self.spacing }
        }
        let rows = labels(y), line = height(y.role)
        // The highest and the lowest number stand half beyond the plot.
        if case .number = y.scale, !rows.isEmpty { top += top > frame.y ? max(0, line / 2 + 1 - Self.spacing) : line / 2 }
        above = Self.reachAbove(panel, height: frame.height - 4 * line, measure: measure)
        if above > 0 { top += max(0, above - (rows.isEmpty ? 0 : line / 2)) }

        // Beside the plot.
        let widest = rows.isEmpty ? 0 : (rows.map { measure($0.text, y.role).width }.max() ?? 0) + 1
        // A name may break or end early. A number that lost a digit would be another number.
        let limit = if case .category = y.scale { min(frame.width * Self.most, widest) } else { widest }
        let side = rows.isEmpty ? 0 : limit + (isOnRight ? beside : leading)
        var left = isOnRight ? 0 : side, right = isOnRight ? side : 0
        if let axis = panel.trailing { right = (axis.ticks.map { measure($0.label, axis.role).width }.max() ?? 0) + look.beside }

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
        // Where both axes have the same unit, the plot may be narrower than the frame.
        let ratio: Double? = if panel.equalUnits, case .number(let a, let b) = x.scale, case .number(let c, let d) = y.scale { (b - a) / (d - c) } else { nil }
        let guess = ratio.map { $0 * max(1, frame.maxY - top - title - (columns.isEmpty ? 0 : below + height(x.role))) } ?? .infinity
        let width = max(1, min(frame.width - left - right, guess))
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
        if let ratio {
            let wide = max(1, min(plot.width, plot.height * ratio).rounded(.down)), high = max(1, (wide / ratio).rounded(.down))
            let across = ((plot.width - wide) / 2).rounded(.down), down = ((plot.height - high) / 2).rounded(.down)
            plot = PlanRect(x: plot.x + across, y: plot.y + down, width: wide, height: high)
            // The title of the y axis goes with its numbers.
            if hasTitle(y), let i = texts.firstIndex(where: { $0.string == y.title }) {
                texts[i].top += down
                texts[i].x = isOnRight ? min(frame.maxX, max(plot.maxX + side, frame.x + measure(y.title, y.role).width)) : max(frame.x, min(plot.x - side, frame.maxX - measure(y.title, y.role).width))
            }
        }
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
            texts.append(Text(string: x.title, role: x.role, color: titles, x: middle, top: ratio == nil ? frame.maxY - height(x.role) : min(frame.maxY - height(x.role), plot.maxY + bottom - height(x.role)), anchor: .center))
        }
        let edge = isOnRight ? plot.maxX + beside : plot.x - leading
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

        if let axis = panel.trailing {
            var last = Double.infinity
            for tick in axis.ticks.sorted(by: { $0.value < $1.value }) {
                guard let place = t.y(.number(tick.value)), last - place >= line * 0.9 else { continue }
                last = place
                texts.append(Text(string: tick.label, role: axis.role, color: color(axis), x: plot.maxX + look.beside, top: place - line / 2, anchor: .left))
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

    /// How far symbols on the left, the right and the lower edge of the plot reach over it, towards the numbers there.
    private static func radiiAtEdges(_ panel: Panel) -> (left: Double, right: Double, bottom: Double) {
        var (left, right, bottom) = (0.0, 0.0, 0.0)
        for case .points(let points) in panel.layers {
            for point in points {
                let radius = point.radius + (point.outlined ? 1 : 0)
                if case .number(let low, let high) = panel.x.scale, case .number(let x) = point.x {
                    left = max(left, radius - (x - low) / (high - low) * 300)
                    right = max(right, radius - (high - x) / (high - low) * 300)
                }
                if case .number(let low, let high) = panel.y.scale, case .number(let y) = point.y { bottom = max(bottom, radius - (y - low) / (high - low) * 150) }
            }
        }
        return (left.rounded(.up), right.rounded(.up), bottom.rounded(.up))
    }

    /// The part of the labels over the marks that has no room in a plot of about this height.
    private static func reachAbove(_ panel: Panel, height: Double, measure: ChartPlan.Measure) -> Double {
        guard case .number(let low, let high) = panel.y.scale, !panel.x.hidden || !panel.y.hidden else { return 0 }
        var most = 0.0
        for case .labels(let labels) in panel.layers {
            for label in labels where label.anchor == .above {
                guard case .number(let y) = label.y else { continue }
                most = max(most, measure(label.text, label.role).height * (label.scale ?? 1) + label.distance - (high - y) / (high - low) * max(1, height * 0.8))
            }
        }
        return most.rounded(.up)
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
