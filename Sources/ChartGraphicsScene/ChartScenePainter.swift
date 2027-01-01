// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import DiagramKit

/// Lays a chart out from the outside in: what stands around the panels, the axes, the marks, and the texts on them.
struct ChartScenePainter {
    let plan: ChartPlan
    let theme: ChartTheme
    let colors: ChartColors
    let typefaces: ChartTypefaces
    let options: ChartSceneOptions
    let pictures: [String: ScenePicture]
    let look: SceneLook
    /// The element of every item of the plan.
    let ids: [DiagramElementID]
    /// Elements that have been added already.
    var seen: Set<DiagramElementID> = []
    /// The symbols at the marks of a colour, where they are no circles. The dots of the legend take their shape.
    private var symbols: [ColorRole: PlanSymbol] = [:]
    var nodes: [SceneNode] = []
    var elements: [DiagramElement] = []
    private(set) var fonts: [String: SceneFont] = [:]

    /// Around the whole drawing, and between its parts.
    static let margin = 12.0, spacing = 8.0

    init(plan: ChartPlan, theme: ChartTheme, colors: ChartColors, typefaces: ChartTypefaces, options: ChartSceneOptions, pictures: [String: ScenePicture]) {
        (self.plan, self.theme, self.colors, self.typefaces, self.options, self.pictures) = (plan, theme, colors, typefaces, options, pictures)
        look = SceneLook(theme, options.finish)
        ids = Self.ids(plan)
    }

    var finish: ChartFinish { options.finish }
    func measure(_ text: String, _ role: TextRole) -> (width: Double, height: Double) { typefaces.measure(text, role) }

    mutating func draw(_ size: SceneSize) throws {
        var frame = PlanRect(x: Self.margin, y: Self.margin, width: max(1, size.width - 2 * Self.margin), height: max(1, size.height - 2 * Self.margin))
        let shares = finish.refinesMarks ? plan.legendShares : []
        // The names at the ends of the lines are the legend already.
        let hasLegend = shares.isEmpty && (plan.dataTable != nil || plan.namesAtEnds(finish, width: frame.width, measure: measure).isEmpty)
        for index in plan.panels.indices where hasLegend {
            for case .points(let points) in plan.finished(index, finish, width: frame.width, height: frame.height, keepsDashes: options.redundancyKeys, measure: measure).panel.layers {
                for point in points where point.symbol != .circle && point.paint.role.isMember { symbols[point.paint.role] = point.symbol }
            }
        }
        heading(&frame, hasLegend: hasLegend)
        footers(&frame)
        if let scale = plan.colorScale { colorScale(scale, &frame) }
        if look.isNative, hasLegend { legend(&frame) }
        if !shares.isEmpty { self.shares(shares, &frame) }
        if let fit = plan.tableFit(finish, width: frame.width, height: frame.height, measure: measure), fit.room == nil {
            guard fit.neededWidth.isFinite else { throw ChartSceneError.unsupported("the data table is too wide for any drawing") }
            throw ChartSceneError.dataTableNeeds(.init(width: max(size.width, fit.neededWidth + 2 * Self.margin), height: max(size.height, size.height - frame.height + fit.neededHeight)))
        }
        var marks: [Mark] = []
        let columns = max(1, plan.panels.count == 1 ? 1 : plan.panelColumns), rows = (plan.panels.count + columns - 1) / columns
        let width = (frame.width - 12 * Double(columns - 1)) / Double(columns), height = (frame.height - Self.spacing * Double(rows - 1)) / Double(max(1, rows))
        for index in plan.panels.indices {
            let own = PlanRect(x: frame.x + Double(index % columns) * (width + 12), y: frame.y + Double(index / columns) * (height + Self.spacing), width: max(1, width), height: max(1, height))
            marks += panel(index, in: own)
        }
        if hasLegend || !shares.isEmpty { legendElements(marks) }
    }

    /// One plot with its axes and everything that stands in it.
    private mutating func panel(_ index: Int, in whole: PlanRect) -> [Mark] {
        var frame = whole
        if let title = plan.panels[index].title {
            let line = measure("0", .chartTitle).height, name = AxisLayout.shortened(title, to: frame.width) { measure($0, .chartTitle).width }
            text(name, .chartTitle, .label, x: frame.x + frame.width / 2, top: frame.y, anchor: .center)
            (frame.y, frame.height) = (frame.y + line + 4, max(1, frame.height - line - 4))
        }
        let finished = plan.finished(index, finish, width: frame.width, height: frame.height, keepsDashes: options.redundancyKeys, showsTable: plan.panels.count == 1 ? nil : false, measure: measure)
        if let footnote = finished.footnote {
            let text = wrapped(footnote, .axisLabel, frame.width), height = measure(text, .axisLabel).height
            self.text(text, .axisLabel, .muted, x: frame.x, top: frame.maxY - height)
            frame.height = max(1, frame.height - height - 4)
        }
        let axes = AxisLayout(finished, in: frame, refines: finish.refinesMarks, look: look, measure: measure)
        let t = PlotTransform(panel: finished.panel, frame: finished.panel.hasRings ? Self.square(axes.plot) : axes.plot)
        let table = TableLayout.drawing(finished, in: t, legend: legendEntries, measure: measure)
        for rule in table.rules { stroke([rule.from, rule.to], look.line.role, opacity: rule.isStrong ? min(1, look.line.opacity * 2) : look.line.opacity, width: look.line.width) }
        grid(axes.minorGrid, opacity: look.line.opacity / 2)
        grid(axes.grid, opacity: look.line.opacity)
        var marks = layers(finished.panel, index, t, grid: axes.grid)
        for text in axes.texts { self.text(text) }
        self.table(table)
        breaks(finished.panel, t, numbersOnRight: axes.isOnRight)
        let hidden = finished.panel.x.hidden && finished.panel.y.hidden
        let labels = directLabels(finished.panel, t, bounds: hidden ? frame : PlanRect(x: t.frame.x - 2, y: t.frame.y - 2 - axes.above, width: t.frame.width + 4, height: t.frame.height + 4 + axes.above))
        if options.redundancyKeys { keys(marks, finished.panel, t, beside: labels.map(\.frame)) }
        directTexts(labels, marks)
        values(finished, t, marks, hasGrid: !axes.grid.isEmpty)
        names(finished, t)
        valueLines(finished, t)
        changes(finished, t)
        marks += itemElements(index, t, marks)
        return marks
    }

    private static func square(_ frame: PlanRect) -> PlanRect {
        let side = min(frame.width, frame.height)
        return PlanRect(x: frame.x + (frame.width - side) / 2, y: frame.y + (frame.height - side) / 2, width: side, height: side)
    }

    // MARK: Around the panel

    /// The title, and the legend where it doesn't stand below the plot.
    mutating func heading(_ frame: inout PlanRect, hasLegend: Bool) {
        func take(_ height: Double) {
            frame.y += height + Self.spacing
            frame.height = max(1, frame.height - height - Self.spacing)
        }
        if let title = options.title, !title.isEmpty {
            let lines = wrapped(title, .chartTitle, frame.width)
            text(lines, .chartTitle, .label, x: frame.x, top: frame.y)
            take(measure(lines, .chartTitle).height)
        }
        if hasLegend, !look.isNative, case let height = legend(from: PlanPoint(frame.x, frame.y), to: frame.maxX), height > 0 { take(height) }
    }

    /// The legend at the lower end of `frame`.
    mutating func legend(_ frame: inout PlanRect) {
        // Drawn once to know its height.
        let (before, names) = (nodes, fonts), height = legend(from: PlanPoint(frame.x, frame.y), to: frame.maxX)
        (nodes, fonts) = (before, names)
        guard height > 0 else { return }
        _ = legend(from: PlanPoint(frame.x, frame.maxY - height), to: frame.maxX)
        frame.height = max(1, frame.height - height - Self.spacing)
    }

    /// Draws the legend and returns its height.
    mutating func legend(from start: PlanPoint, to end: Double) -> Double {
        // The rows of a data table have the names and colours of their series.
        let entries = plan.legendBesideTable(legendEntries)
        guard !entries.isEmpty else { return 0 }
        let gap = hasDots ? 5.0 : 6, apart = hasDots ? 8.0 : 14
        let line = measure("0", .legendLabel).height, row = max(entries.map { swatchSize($0).height }.max() ?? 0, line)
        var x = start.x, y = start.y
        for entry in entries {
            let swatch = swatchSize(entry).width
            let room = end - start.x - swatch - gap, name = AxisLayout.shortened(entry.label, to: room) { measure($0, .legendLabel).width }
            let own = swatch + gap + measure(name, .legendLabel).width
            if x > start.x, x + own > end { (x, y) = (start.x, y + row + 4) }
            self.swatch(entry, center: PlanPoint(x + swatch / 2, y + row / 2))
            text(name, .legendLabel, look.isNative ? .muted : .label, x: x + swatch + gap, top: y + (row - line) / 2, element: .init("legend", entry.label))
            x += own + apart
        }
        return y + row - start.y
    }

    var legendEntries: [LegendEntry] { plan.finishedLegend(finish, keepsDashes: options.redundancyKeys) }
    /// Letters and patterns need more room than a dot has, and dashes and symbols have to be seen.
    private var hasDots: Bool {
        look.isNative && !legendEntries.contains { entry in
            switch entry.swatch {
            case .fill: options.redundancyKeys && entry.key != nil || colors.isPatterned(entry.paint.role)
            case .line(let stroke): !stroke.dash.isEmpty
            case .symbol(let symbol): symbol != .circle
            }
        }
    }

    private func swatchSize(_ entry: LegendEntry) -> (width: Double, height: Double) {
        if hasDots { return (8, 8) }
        return switch entry.swatch {
        case .fill: (options.redundancyKeys && entry.key != nil ? 26 : 14, 14)
        case .line: (24, 14)
        case .symbol: (9, 9)
        }
    }

    private mutating func swatch(_ entry: LegendEntry, center: PlanPoint) {
        let size = swatchSize(entry), element = DiagramElementID("legend", entry.label)
        let box = PlanRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        if hasDots {
            nodes.append(Self.symbol(symbols[entry.paint.role] ?? .circle, box, colors.fill(entry.paint, box: box, isFlat: true), element))
            return
        }
        switch entry.swatch {
        case .fill:
            nodes.append(.shape(.init(.rect(.init(box), corners: .init(look.tiles?.corner(14, 14, tiled: true) ?? 0)), fill: colors.fill(entry.paint, box: box, isFlat: true), element: element)))
            if options.redundancyKeys, let key = entry.key { self.key(key, center, element) }
        case .line(let stroke):
            nodes.append(.shape(.init(.path(Self.commands([PlanPoint(box.x, center.y), PlanPoint(box.maxX, center.y)])), stroke: self.stroke(stroke, entry.paint), element: element)))
        case .symbol(let symbol): nodes.append(Self.symbol(symbol, box, .color(colors.color(entry.paint.role, opacity: entry.paint.opacity)), element))
        }
    }

    /// A ring or a waffle leaves half of the width free, so every part stands beside it with its share, one under the other.
    private mutating func shares(_ shares: [Double], _ frame: inout PlanRect) {
        let line = measure("0", .legendLabel).height, entries = Array(zip(plan.legend, shares)), numbers = shares.map { plan.numberFormat.string(($0 * 1000).rounded() / 10) + " %" }
        let swatch = (entries.map { swatchSize($0.0).width }.max() ?? 0) + 8, number = numbers.map { measure($0, .legendLabel).width }.max() ?? 0
        let room = max(20, frame.width * 0.55 - swatch - 16 - number)
        let names = entries.map { TextLines.broken($0.0.label, width: room, most: 2) { measure($0, .legendLabel).width }.text }
        let wide = names.map { measure($0, .legendLabel).width }.max() ?? 0, heights = names.map { measure($0, .legendLabel).height }, height = heights.reduce(0, +)
        let gap = max(0, min(8, (frame.height - height) / Double(max(1, names.count - 1)))), own = swatch + wide + 16 + number
        let side = min(frame.height, frame.width - own - min(28, frame.width * 0.08)), between = min(28, frame.width * 0.08), left = frame.x + (frame.width - side - between - own) / 2
        let x = left + side + between
        var y = frame.y + (frame.height - height - gap * Double(names.count - 1)) / 2
        for (i, entry) in entries.enumerated() {
            let element = DiagramElementID("legend", entry.0.label)
            self.swatch(entry.0, center: PlanPoint(x + (swatch - 8) / 2, y + line / 2))
            text(names[i], .legendLabel, .label, x: x + swatch, top: y, element: element)
            text(numbers[i], .legendLabel, .muted, x: x + own, top: y, anchor: .right, element: element)
            y += heights[i] + gap
        }
        frame = PlanRect(x: left, y: frame.y + (frame.height - side) / 2, width: side, height: side)
    }

    /// The key of the colours that stand for numbers, below the plot.
    private mutating func colorScale(_ scale: ColorScale, _ frame: inout PlanRect) {
        let line = measure("0", .legendLabel).height, title = measure(scale.title, .legendLabel).width, isBeside = 200 + 10 + title <= frame.width
        let width = min(200, frame.width), height = 10 + 2 + line + (isBeside || title == 0 ? 0 : line), top = frame.maxY - height
        let box = PlanRect(x: frame.x, y: top, width: width, height: 10)
        nodes.append(.shape(.init(.rect(.init(box)), fill: .linear(from: .init(x: box.x, y: box.y), to: .init(x: box.maxX, y: box.y), stops: colors.scale))))
        var end = -Double.infinity
        for (i, tick) in scale.ticks.enumerated() {
            let (x, anchor): (Double, SceneText.Anchor) = scale.ticks.count == 1 || i > 0 && i < scale.ticks.count - 1 ? (box.x + width / 2, .center) : i == 0 ? (box.x, .left) : (box.maxX, .right)
            let own = measure(tick.label, .legendLabel).width, left = anchor == .left ? x : anchor == .center ? x - own / 2 : x - own
            // The ends of the scale say more than its middle.
            if anchor == .center, scale.ticks.count > 1, left < end + 4 || x + own / 2 + 4 > box.maxX - measure(scale.ticks.last?.label ?? "", .legendLabel).width { continue }
            end = left + own
            text(tick.label, .legendLabel, finish.refinesMarks ? .muted : .label, x: x, top: box.maxY + 2, anchor: anchor)
        }
        let name = AxisLayout.shortened(scale.title, to: frame.width) { measure($0, .legendLabel).width }
        if title > 0 { text(name, .legendLabel, .label, x: isBeside ? box.maxX + 10 : box.x, top: isBeside ? box.y - max(0, line - 10) / 2 : box.maxY + 2 + line) }
        frame.height = max(1, frame.height - height - Self.spacing)
    }

    /// The numbers below or beside the plot.
    mutating func table(_ drawing: TableLayout.Drawing) {
        let entries = legendEntries
        for swatch in drawing.swatches { self.swatch(entries[swatch.legend], center: swatch.center) }
        for text in drawing.texts {
            let anchor: AxisLayout.Anchor = switch text.alignment { case .leading: .left; case .center: .center; case .trailing: .right }
            let x = switch text.alignment { case .leading: text.frame.x; case .center: text.frame.x + text.frame.width / 2; case .trailing: text.frame.maxX }
            self.text(.init(string: text.text, role: text.role, color: text.color, x: x, top: text.frame.y, anchor: anchor, scale: text.scale))
        }
    }

    /// The notes, and below them the entries behind the member that stands for several small ones.
    mutating func footers(_ frame: inout PlanRect) {
        var texts = options.showsNotes && !plan.notes.isEmpty ? [wrapped(plan.notes.joined(separator: " · "), .swatchCaption, frame.width)] : []
        if let note = plan.othersNote { texts.append(note.text(width: frame.width) { measure($0, .swatchCaption).width }) }
        for text in texts.reversed() {
            let height = measure(text, .swatchCaption).height
            self.text(text, .swatchCaption, .muted, x: frame.x, top: frame.maxY - height)
            frame.height = max(1, frame.height - height - Self.spacing)
        }
    }

    func wrapped(_ text: String, _ role: TextRole, _ width: Double) -> String {
        TextLines.broken(text, width: width, most: .max) { measure($0, role).width }.text
    }

    // MARK: Marks

    struct Mark {
        var id: DiagramElementID, box: PlanRect, role: ColorRole, key: String?
    }

    mutating func bars(_ bars: [Layer.Bar], _ horizontal: Bool, _ panel: Panel, _ index: Int, _ t: PlotTransform) -> [Mark] {
        let frame = t.frame, axis = horizontal ? panel.x : panel.y, touching = MarkGaps.touching(bars), seams = StackSeams.overlaps(bars)
        var places: [String: Int] = [:], counts: [String: Int] = [:]
        if case .category(let names) = (horizontal ? panel.y : panel.x).scale { for (i, name) in names.enumerated() { places[name] = i } }
        for case .bars(let all, _) in panel.layers { for bar in all { counts[bar.category, default: 0] += 1 } }
        var marks: [Mark] = [], own: [(place: Int, element: DiagramElement)] = []
        for (i, bar) in bars.enumerated() {
            guard let span = panel.span(of: bar, in: t, horizontal: horizontal),
                  var a = horizontal ? t.x(.number(bar.start)) : t.y(.number(bar.start)), var b = horizontal ? t.x(.number(bar.end)) : t.y(.number(bar.end)) else { continue }
            // Subgroups share the band, and each leaves a part of its share free.
            let share = if case .ratio(let ratio) = bar.width, bar.dodge != nil { look.isNative ? SceneLook.groupShare : ratio } else { 1.0 }
            let middle = (span.from + span.to) / 2, thick = (span.to - span.from) * share
            func box() -> PlanRect {
                let low = min(a, b), long = abs(a - b)
                return horizontal ? PlanRect(x: low, y: middle - thick / 2, width: long, height: thick) : PlanRect(x: middle - thick / 2, y: low, width: thick, height: long)
            }
            // Of several bars in one category, each takes the pointer on itself. A lone one takes it in the whole column.
            let isAlone = bar.dodge != nil || counts[bar.category] == 1, whole = box()
            let column = horizontal ? PlanRect(x: isAlone ? frame.x : whole.x, y: span.from, width: isAlone ? frame.width : whole.width, height: span.to - span.from)
                : PlanRect(x: span.from, y: isAlone ? frame.y : whole.y, width: span.to - span.from, height: isAlone ? frame.height : whole.height)
            let forward = b >= a ? 1.0 : -1.0
            if look.gap > 0 {
                let inset = MarkGaps.inset(look.gap, length: abs(a - b)) * forward
                if touching[i].start { a += inset }
                if touching[i].end { b -= inset }
            } else {
                // Without a gap a piece goes on for a point under its neighbour, or the background would shine through.
                if seams[i].start != 0 { a -= forward }
                if seams[i].end != 0 { b += forward }
            }
            let series = bar.dodge ?? (isAlone ? nil : plan.legend.first { $0.paint.role == bar.paint.role }?.label)
            let box = box(), known = item(bar.id, index), id = known.map { ids[$0] } ?? DiagramElementID("mark", keys: [bar.category] + [series].compactMap(\.self))
            nodes.append(.shape(.init(look.outline(box, corners(bar, box, horizontal, touching[i])), fill: colors.fill(bar.paint, box: box), element: id)))
            marks.append(Mark(id: id, box: box, role: bar.paint.role, key: bar.key))
            guard measuresBars || known == nil else { continue }
            seen.insert(id)
            own.append((places[bar.category] ?? 0, DiagramElement(id, role: "mark", label: id.keys.joined(separator: ", "), value: value(of: bar, on: axis, panel.valueBreak),
                                                                  hint: (known.map { plan.items[$0] } ?? item(bar, horizontal))?.hint, hitArea: .outline(.rect(.init(column))))))
        }
        // Along the axis, and within a category in the order of the legend.
        elements += own.enumerated().sorted { ($0.element.place, $0.offset) < ($1.element.place, $1.offset) }.map(\.element.element)
        return marks
    }

    /// The length of a bar as its axis says it, with the unit.
    func value(of bar: Layer.Bar, on axis: Axis, _ cut: ValueBreak?) -> String {
        func real(_ value: Double) -> Double { cut?.value(value) ?? value }
        let length = bar.start == 0 ? real(bar.end) : real(bar.end) - real(bar.start)
        if axis.ticks.contains(where: { $0.label.contains("%") }), case .number(_, let high) = axis.scale {
            return plan.numberFormat.exact((abs(length) * (high <= 1.5 ? 100 : 1) * 10).rounded() / 10) + " %"
        }
        // An axis to both sides may write its numbers without a sign.
        let isUnsigned = axis.ticks.contains { $0.value < 0 && $0.label.first?.isNumber == true }, number = isUnsigned ? abs(length) : length
        let text = plan.numberFormat.grouped(bar.start == 0 ? plan.numberFormat.exact(number) : plan.numberFormat.string(number))
        return axis.title.isEmpty ? text : "\(text) \(axis.title)"
    }

    /// The row of the data behind a bar. A bar and its item have the same place and value, and the bar knows the number of its row.
    func item(_ bar: Layer.Bar, _ horizontal: Bool) -> ChartItem? {
        func belongs(_ item: ChartItem) -> Bool { (horizontal ? item.y : item.x) == .category(bar.category) && (horizontal ? item.x : item.y) == .number(bar.end) }
        if let row = Int(bar.id.dropFirst(3)), plan.items.indices.contains(row), belongs(plan.items[row]) { return plan.items[row] }
        return plan.items.first(where: belongs)
    }

    /// A bar is square where it stands on its baseline or meets another piece. The plain finish rounds all corners.
    func corners(_ bar: Layer.Bar, _ box: PlanRect, _ horizontal: Bool, _ touches: (start: Bool, end: Bool)) -> SceneOutline.Corners {
        let radius = max(0, min(look.radius ?? 2, box.width / 2, box.height / 2))
        guard look.radius != nil else { return .init(radius) }
        guard finish.refinesMarks else { return .init(radius) }
        let start = bar.start == 0 || bar.standsOnStart == true || touches.start ? 0 : radius, end = touches.end ? 0 : radius, (low, high) = bar.end >= bar.start ? (start, end) : (end, start)
        return horizontal ? .init(topLeft: low, topRight: high, bottomRight: high, bottomLeft: low) : .init(topLeft: high, topRight: high, bottomRight: low, bottomLeft: low)
    }

    mutating func breaks(_ panel: Panel, _ t: PlotTransform, numbersOnRight: Bool) {
        for sign in BreakLayout.signs(panel, in: t) {
            // The sign stands at the numbers of the axis.
            let isMoved = numbersOnRight && sign.isOnAxis, shift = isMoved ? t.frame.width : 0
            func moved(_ point: PlanPoint) -> PlanPoint { PlanPoint(point.x + shift, point.y) }
            fill(sign.band.map(moved), colors.color(.background))
            nodes.append(.shape(.init(.path(sign.edges.flatMap { Self.commands([moved($0.a), moved($0.b)]) }), stroke: .init(colors.color(.label), width: 1.25, cap: .round))))
        }
    }

    /// Letters stand in the middle of bars, and in other marks where they are free. They move aside for a label.
    private mutating func keys(_ marks: [Mark], _ panel: Panel, _ t: PlotTransform, beside labels: [PlanRect]) {
        for mark in marks {
            guard let key = mark.key, case let size = measure(key, .legendLabel), mark.box.width >= size.width, mark.box.height >= size.height * 0.8 else { continue }
            self.key(key, PlanPoint(mark.box.x + mark.box.width / 2, mark.box.y + mark.box.height / 2), mark.id)
        }
        var others = panel
        others.layers = panel.layers.filter { if case .bars = $0 { false } else { true } }
        for place in KeyPlacement.places(others, t, measure: { measure($0, .legendLabel) }) {
            let size = measure(place.key, .legendLabel), width = size.width + 2
            let own = PlanRect(x: place.center.x - width / 2, y: place.center.y - size.height / 2, width: width, height: size.height)
            let label = labels.first { $0.intersects(own) }
            key(place.key, label.map { PlanPoint($0.x - width / 2 - 3, $0.y + $0.height / 2) } ?? place.center, element(at: place.center, marks))
        }
    }

    mutating func key(_ key: String, _ center: PlanPoint, _ element: DiagramElementID?) {
        let size = measure(key, .legendLabel), plate = PlanRect(x: center.x - size.width / 2 - 1, y: center.y - size.height / 2, width: size.width + 2, height: size.height)
        nodes.append(.shape(.init(.rect(.init(plate)), fill: .color(colors.color(.background, opacity: 0.8)), element: element)))
        text(key, .legendLabel, .label, x: center.x, top: plate.y, anchor: .center, element: element)
    }

    /// The numbers at the ends of the bars belong to them.
    mutating func values(_ finished: FinishedPanel, _ t: PlotTransform, _ marks: [Mark], hasGrid: Bool) {
        for end in finished.values {
            guard let p = t.point(end.x, end.y) else { continue }
            let size = measure(end.text, .axisLabel), w = size.width / 2 + ChartPlan.endGap + finished.markRadius, h = (size.height + ChartPlan.endGap) / 2 + finished.markRadius
            let horizontal = if case .category = finished.panel.y.scale { true } else { false }, shift = end.shift * (horizontal ? t.unit.y : t.unit.x)
            let foot = horizontal ? PlanPoint(p.x, p.y + shift) : PlanPoint(p.x + shift, p.y)
            let center = switch end.side {
            case .leading: PlanPoint(foot.x - w, foot.y)
            case .trailing: PlanPoint(foot.x + w, foot.y)
            case .above: PlanPoint(foot.x, foot.y - h)
            case .below: PlanPoint(foot.x, foot.y + h)
            case .center: foot
            }
            let mark = element(at: foot, marks)
            let top = center.y - size.height / 2
            if let plate = colors.plate(end.role) ?? (hasGrid && end.role == .label ? colors.color(.background) : nil) {
                nodes.append(.shape(.init(.rect(.init(x: center.x - size.width / 2, y: top, width: size.width, height: size.height)), fill: .color(plate), element: mark)))
            }
            text(end.text, .axisLabel, end.role, x: center.x, top: top, anchor: .center, element: mark, tint: end.role.isMember ? colors.name(end.role) : nil)
        }
    }

    mutating func legendElements(_ marks: [Mark]) {
        for entry in plan.finishedLegend(finish, keepsDashes: options.redundancyKeys) {
            elements.append(DiagramElement(.init("legend", entry.label), role: "legend", label: entry.label, related: marks.filter { $0.role == entry.paint.role }.map(\.id).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }))
        }
    }

    // MARK: Annotations

    mutating func valueLines(_ finished: FinishedPanel, _ t: PlotTransform) {
        let drawings = ValueLineLayout.drawings(finished, in: t, measure: measure)
        func id(_ index: Int) -> DiagramElementID { .init("line", String(index)) }
        for (i, drawing) in drawings.enumerated() {
            for piece in drawing.pieces { stroke([piece.a, piece.b], .label, width: ValueLineLayout.width, dash: ValueLineLayout.dash, element: id(i)) }
        }
        // No line runs over a name.
        for (i, drawing) in drawings.enumerated() {
            let label = drawing.label, plate = PlanRect(x: label.x - 2, y: label.y, width: label.width + 4, height: label.height)
            nodes.append(.shape(.init(.rect(.init(plate), corners: .init(3)), fill: .color(colors.color(.background)), element: id(i))))
            text(drawing.line.text, .axisLabel, .label, x: label.x + label.width / 2, top: label.y, anchor: .center, element: id(i))
            elements.append(DiagramElement(id(i), role: "line", label: drawing.line.text))
        }
    }

    mutating func changes(_ finished: FinishedPanel, _ t: PlotTransform) {
        let drawings = ChangeLayout.drawings(finished, in: t, measure: measure)
        var seen: [DiagramElementID: Int] = [:]
        let ids = drawings.map { drawing -> DiagramElementID in
            var id = DiagramElementID("change", keys: names(drawing.change.from) + names(drawing.change.to))
            seen[id, default: 0] += 1
            // Two arrows can join the same marks, one with a percentage and one with a difference.
            if let count = seen[id], count > 1 { id.keys.append(String(count)) }
            return id
        }
        for (drawing, id) in zip(drawings, ids) {
            if drawing.change.position == .middle {
                stroke(drawing.line, .background, width: ChangeLayout.width + 3, element: id)
                nodes.append(.shape(.init(.path(Self.commands(drawing.head) + [.close]), stroke: .init(colors.color(.background), width: 3), element: id)))
            }
            for guide in drawing.guides { stroke([guide.a, guide.b], .label, width: ChangeLayout.width / 2, element: id) }
            stroke(drawing.line, .label, width: ChangeLayout.width, element: id)
            fill(drawing.head, colors.color(.label), element: id)
        }
        // No line runs over a number, so the badges come after all arrows.
        for (drawing, id) in zip(drawings, ids) {
            let badge = drawing.badge, change = drawing.change
            nodes.append(.shape(.init(.rect(.init(badge), corners: .init(min(badge.width, badge.height) / 2)), fill: .color(colors.color(.background)), stroke: .init(colors.color(.label), width: 1), element: id)))
            text(change.text, .axisLabel, .label, x: badge.x + badge.width / 2, top: badge.y + (badge.height - measure(change.text, .axisLabel).height) / 2, anchor: .center, element: id)
            let ends = [change.from, change.to].map(names)
            elements.append(DiagramElement(id, role: "change", label: ends.map { $0.joined(separator: ", ") }.joined(separator: " – "), value: change.text, related: ends.map { .init("mark", keys: $0) }))
        }
    }

    func names(_ end: Change.End) -> [String] {
        let place = switch end.place { case .category(let name): name; case .number(let value): plan.numberFormat.exact(value) }
        return [place] + [end.part].compactMap(\.self)
    }

    // MARK: Drawing

    static func commands(_ points: [PlanPoint]) -> [SceneOutline.Command] { points.enumerated().map { $0 == 0 ? .move(.init($1)) : .line(.init($1)) } }

    /// Lines in one path, so that they don't get darker where they cross.
    private mutating func grid(_ lines: [(from: PlanPoint, to: PlanPoint)], opacity: Double) {
        guard !lines.isEmpty else { return }
        nodes.append(.shape(.init(.path(lines.flatMap { Self.commands([$0.from, $0.to]) }), stroke: .init(colors.color(look.line.role, opacity: opacity), width: look.line.width))))
    }

    mutating func stroke(_ points: [PlanPoint], _ role: ColorRole, opacity: Double = 1, width: Double, dash: [Double] = [], element: DiagramElementID? = nil) {
        nodes.append(.shape(.init(.path(Self.commands(points)), stroke: .init(colors.color(role, opacity: opacity), width: width, dash: dash), element: element)))
    }

    mutating func fill(_ points: [PlanPoint], _ color: DiagramColor, element: DiagramElementID? = nil) {
        nodes.append(.shape(.init(.path(Self.commands(points) + [.close]), fill: .color(color), element: element)))
    }

    mutating func text(_ text: AxisLayout.Text) {
        guard text.isUpright else {
            let anchor: SceneText.Anchor = switch text.anchor { case .left: .left; case .center: .center; case .right: .right }
            self.text(text.string, text.role, text.color, x: text.x, top: text.top, anchor: anchor, scale: text.scale)
            return
        }
        // The line runs down, with its baseline on the left.
        let face = typefaces[text.role]
        line(text.string, text.role, text.color, at: .init(x: text.x - (face.baseline - face.lineHeight / 2) * text.scale, y: text.top), .left, scale: text.scale, rotation: 90)
    }

    mutating func text(_ string: String, _ role: TextRole, _ color: ColorRole, x: Double, top: Double, anchor: SceneText.Anchor = .left, scale: Double = 1, element: DiagramElementID? = nil, tint: DiagramColor? = nil) {
        let face = typefaces[role]
        for (i, own) in string.split(separator: "\n", omittingEmptySubsequences: false).enumerated() where !own.isEmpty {
            line(String(own), role, color, at: .init(x: x, y: top + (Double(i) * face.lineHeight + face.baseline) * scale), anchor, scale: scale, element: element, tint: tint)
        }
    }

    mutating func line(_ string: String, _ role: TextRole, _ color: ColorRole, at position: ScenePoint, _ anchor: SceneText.Anchor, scale: Double = 1, rotation: Double = 0, element: DiagramElementID? = nil, tint: DiagramColor? = nil) {
        let face = typefaces[role]
        // Roles with the same font share it.
        let name = fonts.first { $0.value == face.font }?.key ?? role.rawValue
        fonts[name] = face.font
        var text = SceneText(string, at: position, anchor: anchor, font: name, size: face.size * scale, width: face.width(string) * scale, color: tint ?? colors.color(color), element: element)
        (text.tracking, text.rotation) = (face.tracking * scale, rotation)
        nodes.append(.text(text))
    }
}

extension Panel {
    var hasRings: Bool { layers.contains { if case .sectors = $0 { true } else { false } } }
}

extension ScenePoint {
    init(_ point: PlanPoint) { self.init(x: point.x, y: point.y) }
}

extension SceneRect {
    init(_ rect: PlanRect) { self.init(x: rect.x, y: rect.y, width: rect.width, height: rect.height) }
}
