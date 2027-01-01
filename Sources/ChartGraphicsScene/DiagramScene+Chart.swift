// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import DiagramKit

public enum ChartSceneError: Error, Equatable {
    /// The shared scene can't show this chart yet. The text says what is missing.
    case unsupported(String)
    case invalidSize
    /// The data table has no room. This size has it.
    case dataTableNeeds(SceneSize)
}

/// How a chart is laid out in a scene.
public struct ChartSceneOptions: Hashable, Sendable {
    public var finish: ChartFinish
    /// Written over the drawing. `nil` leaves the title to the document around it.
    public var title: String?
    /// Units, methods and definitions below the drawing.
    public var showsNotes: Bool
    /// Letters inside the marks, for readers who don't tell the colours apart.
    public var redundancyKeys: Bool

    public init(finish: ChartFinish = .refined, title: String? = nil, showsNotes: Bool = false, redundancyKeys: Bool = false) {
        (self.finish, self.title, self.showsNotes, self.redundancyKeys) = (finish, title, showsNotes, redundancyKeys)
    }
}

extension DiagramScene {
    /// The charts that ``init(_:theme:typefaces:size:options:)`` can lay out.
    public static let chartProfiles: Set<String> = Set([
        "vertical-category-column", "grouped-column", "horizontal-ranked-bar", "stacked-absolute-column", "stacked-proportion-column", "horizontal-stacked-composition",
        "horizontal-stacked-proportion", "diverging-bar", "diverging-stacked-bar", "overlapping-category-bars", "population-pyramid",
    ].map { "keyed-measures/bar/" + $0 } + ["indexed-series/rank-frames/ranked-bar-sequence"])

    /// A chart as the shared scene, without Swift Charts and on every platform. `size` is in points.
    ///
    /// Marks, entries of the legend, change arrows and lines at a value become elements. The IDs of marks and arrows are made of the
    /// data, such as `mark` with `2025` and `Direct`. A mark also takes the pointer in the empty part of its column. The texts for the
    /// pointer come from ``ChartRequest/interaction``.
    public init(_ plan: ChartPlan, theme: ChartTheme, typefaces: ChartTypefaces, size: SceneSize, options: ChartSceneOptions = .init()) throws {
        guard Self.chartProfiles.contains(plan.selector) else { throw ChartSceneError.unsupported("'\(plan.selector)' has no scene yet") }
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { throw ChartSceneError.invalidSize }
        var options = options
        (options.finish.values, options.finish.grid) = (theme.host?.values, theme.host?.grid)
        // The letters stand in the middle of the marks.
        if options.redundancyKeys, options.finish.values != nil, options.finish.values != .hidden { options.finish.values = .outsideEnd }
        var painter = ChartScenePainter(plan: plan, theme: theme, colors: try ChartColors(plan, theme: theme, finish: options.finish), typefaces: typefaces, options: options)
        try painter.draw(size)
        self.init(size: size, background: painter.colors.color(.background), title: options.title ?? "", summary: plan.summary,
                  nodes: painter.nodes, elements: painter.elements, resources: .init(fonts: painter.fonts, tiles: painter.colors.tiles))
    }
}

private struct ChartScenePainter {
    let plan: ChartPlan
    let theme: ChartTheme
    let colors: ChartColors
    let typefaces: ChartTypefaces
    let options: ChartSceneOptions
    let look: SceneLook
    private(set) var nodes: [SceneNode] = []
    private(set) var elements: [DiagramElement] = []
    private(set) var fonts: [String: SceneFont] = [:]

    /// Around the whole drawing, and between its parts.
    private static let margin = 12.0, spacing = 8.0

    init(plan: ChartPlan, theme: ChartTheme, colors: ChartColors, typefaces: ChartTypefaces, options: ChartSceneOptions) {
        (self.plan, self.theme, self.colors, self.typefaces, self.options) = (plan, theme, colors, typefaces, options)
        look = SceneLook(theme, options.finish)
    }

    private var finish: ChartFinish { options.finish }
    private func measure(_ text: String, _ role: TextRole) -> (width: Double, height: Double) { typefaces.measure(text, role) }

    mutating func draw(_ size: SceneSize) throws {
        var frame = PlanRect(x: Self.margin, y: Self.margin, width: max(1, size.width - 2 * Self.margin), height: max(1, size.height - 2 * Self.margin))
        heading(&frame)
        footers(&frame)
        if look.isNative { legend(&frame) }
        if let fit = plan.tableFit(finish, width: frame.width, height: frame.height, measure: measure), fit.room == nil {
            guard fit.neededWidth.isFinite else { throw ChartSceneError.unsupported("the data table is too wide for any drawing") }
            throw ChartSceneError.dataTableNeeds(.init(width: max(size.width, fit.neededWidth + 2 * Self.margin), height: max(size.height, size.height - frame.height + fit.neededHeight)))
        }
        let finished = plan.finished(0, finish, width: frame.width, height: frame.height, keepsDashes: options.redundancyKeys, measure: measure)
        let axes = AxisLayout(finished, in: frame, refines: finish.refinesMarks, look: look, measure: measure)
        let t = PlotTransform(panel: finished.panel, frame: axes.plot)
        let table = TableLayout.drawing(finished, in: t, legend: legendEntries, measure: measure)
        for rule in table.rules { stroke([rule.from, rule.to], look.line.role, opacity: rule.isStrong ? min(1, look.line.opacity * 2) : look.line.opacity, width: look.line.width) }
        for line in axes.minorGrid { stroke([line.from, line.to], look.line.role, opacity: look.line.opacity / 2, width: look.line.width) }
        for line in axes.grid { stroke([line.from, line.to], look.line.role, opacity: look.line.opacity, width: look.line.width) }
        let marks = try layers(finished.panel, t, hasGrid: !axes.grid.isEmpty)
        for text in axes.texts { self.text(text) }
        self.table(table)
        breaks(finished.panel, t, numbersOnRight: axes.isOnRight)
        if options.redundancyKeys { keys(marks) }
        values(finished, t, marks, hasGrid: !axes.grid.isEmpty)
        valueLines(finished, t)
        changes(finished, t)
        legendElements(marks)
    }

    // MARK: Around the panel

    /// The title, and the legend where it doesn't stand below the plot.
    private mutating func heading(_ frame: inout PlanRect) {
        func take(_ height: Double) {
            frame.y += height + Self.spacing
            frame.height = max(1, frame.height - height - Self.spacing)
        }
        if let title = options.title, !title.isEmpty {
            let lines = wrapped(title, .chartTitle, frame.width)
            text(lines, .chartTitle, .label, x: frame.x, top: frame.y)
            take(measure(lines, .chartTitle).height)
        }
        if !look.isNative, case let height = legend(from: PlanPoint(frame.x, frame.y), to: frame.maxX), height > 0 { take(height) }
    }

    /// The legend at the lower end of `frame`.
    private mutating func legend(_ frame: inout PlanRect) {
        // Drawn once to know its height.
        let (before, names) = (nodes, fonts), height = legend(from: PlanPoint(frame.x, frame.y), to: frame.maxX)
        (nodes, fonts) = (before, names)
        guard height > 0 else { return }
        _ = legend(from: PlanPoint(frame.x, frame.maxY - height), to: frame.maxX)
        frame.height = max(1, frame.height - height - Self.spacing)
    }

    /// Draws the legend and returns its height.
    private mutating func legend(from start: PlanPoint, to end: Double) -> Double {
        // The rows of a data table have the names and colours of their series.
        let entries = plan.legendBesideTable(legendEntries)
        guard !entries.isEmpty else { return 0 }
        let side = hasDots ? 8.0 : 14, gap = hasDots ? 5.0 : 6, apart = hasDots ? 8.0 : 14
        let line = measure("0", .legendLabel).height, row = max(side, line)
        var x = start.x, y = start.y
        for entry in entries {
            let key = options.redundancyKeys ? entry.key : nil, swatch = key == nil ? side : 26, element = DiagramElementID("legend", entry.label)
            let room = end - start.x - swatch - gap, name = AxisLayout.shortened(entry.label, to: room) { measure($0, .legendLabel).width }
            let own = swatch + gap + measure(name, .legendLabel).width
            if x > start.x, x + own > end { (x, y) = (start.x, y + row + 4) }
            self.swatch(entry, center: PlanPoint(x + swatch / 2, y + row / 2))
            text(name, .legendLabel, look.isNative ? .muted : .label, x: x + swatch + gap, top: y + (row - line) / 2, element: element)
            x += own + apart
        }
        return y + row - start.y
    }

    private var legendEntries: [LegendEntry] { plan.finishedLegend(finish, keepsDashes: options.redundancyKeys) }
    /// Letters and patterns need more room than a dot has.
    private var hasDots: Bool { look.isNative && !legendEntries.contains { options.redundancyKeys && $0.key != nil || colors.isPatterned($0.paint.role) } }

    private mutating func swatch(_ entry: LegendEntry, center: PlanPoint) {
        let key = options.redundancyKeys ? entry.key : nil, side = hasDots ? 8.0 : 14, width = key == nil ? side : 26, element = DiagramElementID("legend", entry.label)
        let radius = MarkShape(theme.shape)?.corner(14, 14, tiled: true) ?? 0, box = PlanRect(x: center.x - width / 2, y: center.y - side / 2, width: width, height: side)
        nodes.append(.shape(.init(hasDots ? .ellipse(.init(box)) : .rect(.init(box), corners: .init(radius)), fill: colors.fill(entry.paint, box: box, isFlat: true), element: element)))
        if let key { self.key(key, center, element) }
    }

    /// The numbers below or beside the plot.
    private mutating func table(_ drawing: TableLayout.Drawing) {
        let entries = legendEntries
        for swatch in drawing.swatches { self.swatch(entries[swatch.legend], center: swatch.center) }
        for text in drawing.texts {
            let anchor: AxisLayout.Anchor = switch text.alignment { case .leading: .left; case .center: .center; case .trailing: .right }
            let x = switch text.alignment { case .leading: text.frame.x; case .center: text.frame.x + text.frame.width / 2; case .trailing: text.frame.maxX }
            self.text(.init(string: text.text, role: text.role, color: text.color, x: x, top: text.frame.y, anchor: anchor, scale: text.scale))
        }
    }

    /// The notes, and below them the entries behind the member that stands for several small ones.
    private mutating func footers(_ frame: inout PlanRect) {
        var texts = options.showsNotes && !plan.notes.isEmpty ? [wrapped(plan.notes.joined(separator: " · "), .swatchCaption, frame.width)] : []
        if let note = plan.othersNote { texts.append(note.text(width: frame.width) { measure($0, .swatchCaption).width }) }
        for text in texts.reversed() {
            let height = measure(text, .swatchCaption).height
            self.text(text, .swatchCaption, .muted, x: frame.x, top: frame.maxY - height)
            frame.height = max(1, frame.height - height - Self.spacing)
        }
    }

    private func wrapped(_ text: String, _ role: TextRole, _ width: Double) -> String {
        TextLines.broken(text, width: width, most: .max) { measure($0, role).width }.text
    }

    // MARK: Marks

    private struct Mark {
        var id: DiagramElementID, box: PlanRect, role: ColorRole, key: String?
    }

    private mutating func layers(_ panel: Panel, _ t: PlotTransform, hasGrid: Bool) throws -> [Mark] {
        var marks: [Mark] = []
        // Marks cover the lines of the axes.
        let layers = look.isNative ? panel.layers.filter(\.isRules) + panel.layers.filter { !$0.isRules } : panel.layers
        for layer in layers {
            switch layer {
            case .bars(let bars, let horizontal): marks += self.bars(bars, horizontal, panel, t)
            case .rules(let rules):
                for rule in rules {
                    guard rule.from == nil, rule.to == nil else { throw ChartSceneError.unsupported("a rule across a part of the plot has no scene yet") }
                    let line = switch rule.direction {
                    case .horizontal: t.y(rule.at).map { [PlanPoint(t.frame.x, $0), PlanPoint(t.frame.maxX, $0)] }
                    case .vertical: t.x(rule.at).map { [PlanPoint($0, t.frame.y), PlanPoint($0, t.frame.maxY)] }
                    }
                    if look.isNative, rule.stroke.width == nil {
                        // The baseline is a line of the grid like the others.
                        if let line, let width = theme.host?.lineWidth.map({ _ in theme.strokeWidthPoints }) ?? (hasGrid ? nil : look.line.width) { stroke(line, look.line.role, opacity: look.line.opacity, width: width) }
                        continue
                    }
                    let width = rule.stroke.width ?? theme.strokeWidthPoints
                    if let line { stroke(line, rule.paint.role, opacity: rule.paint.opacity, width: width, dash: rule.stroke.dash.map { $0 * max(1, width) }) }
                }
            default: throw ChartSceneError.unsupported("a layer of this chart has no scene yet")
            }
        }
        return marks
    }

    private mutating func bars(_ bars: [Layer.Bar], _ horizontal: Bool, _ panel: Panel, _ t: PlotTransform) -> [Mark] {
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
            let box = box(), id = DiagramElementID("mark", keys: [bar.category] + [series].compactMap(\.self))
            nodes.append(.shape(.init(look.outline(box, corners(bar, box, horizontal, touching[i])), fill: colors.fill(bar.paint, box: box), element: id)))
            marks.append(Mark(id: id, box: box, role: bar.paint.role, key: bar.key))
            own.append((places[bar.category] ?? 0, DiagramElement(id, role: "mark", label: id.keys.joined(separator: ", "), value: value(of: bar, on: axis, panel.valueBreak),
                                                                  hint: item(bar, horizontal)?.hint, hitArea: .outline(.rect(.init(column))))))
        }
        // Along the axis, and within a category in the order of the legend.
        elements += own.enumerated().sorted { ($0.element.place, $0.offset) < ($1.element.place, $1.offset) }.map(\.element.element)
        return marks
    }

    /// The length of a bar as its axis says it, with the unit.
    private func value(of bar: Layer.Bar, on axis: Axis, _ cut: ValueBreak?) -> String {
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
    private func item(_ bar: Layer.Bar, _ horizontal: Bool) -> ChartItem? {
        func belongs(_ item: ChartItem) -> Bool { (horizontal ? item.y : item.x) == .category(bar.category) && (horizontal ? item.x : item.y) == .number(bar.end) }
        if let row = Int(bar.id.dropFirst(3)), plan.items.indices.contains(row), belongs(plan.items[row]) { return plan.items[row] }
        return plan.items.first(where: belongs)
    }

    /// A bar is square where it stands on its baseline or meets another piece. The plain finish rounds all corners.
    private func corners(_ bar: Layer.Bar, _ box: PlanRect, _ horizontal: Bool, _ touches: (start: Bool, end: Bool)) -> SceneOutline.Corners {
        let radius = max(0, min(look.radius ?? 2, box.width / 2, box.height / 2))
        guard look.radius != nil else { return .init(radius) }
        guard finish.refinesMarks else { return .init(radius) }
        let start = bar.start == 0 || bar.standsOnStart == true || touches.start ? 0 : radius, end = touches.end ? 0 : radius, (low, high) = bar.end >= bar.start ? (start, end) : (end, start)
        return horizontal ? .init(topLeft: low, topRight: high, bottomRight: high, bottomLeft: low) : .init(topLeft: high, topRight: high, bottomRight: low, bottomLeft: low)
    }

    private mutating func breaks(_ panel: Panel, _ t: PlotTransform, numbersOnRight: Bool) {
        for sign in BreakLayout.signs(panel, in: t) {
            // The sign stands at the numbers of the axis.
            let isMoved = numbersOnRight && sign.isOnAxis, shift = isMoved ? t.frame.width : 0
            func moved(_ point: PlanPoint) -> PlanPoint { PlanPoint(point.x + shift, point.y) }
            fill(sign.band.map(moved), colors.color(.background))
            nodes.append(.shape(.init(.path(sign.edges.flatMap { Self.commands([moved($0.a), moved($0.b)]) }), stroke: .init(colors.color(.label), width: 1.25, cap: .round))))
        }
    }

    private mutating func keys(_ marks: [Mark]) {
        for mark in marks {
            guard let key = mark.key, case let size = measure(key, .legendLabel), mark.box.width >= size.width, mark.box.height >= size.height * 0.8 else { continue }
            self.key(key, PlanPoint(mark.box.x + mark.box.width / 2, mark.box.y + mark.box.height / 2), mark.id)
        }
    }

    private mutating func key(_ key: String, _ center: PlanPoint, _ element: DiagramElementID) {
        let size = measure(key, .legendLabel), plate = PlanRect(x: center.x - size.width / 2 - 1, y: center.y - size.height / 2, width: size.width + 2, height: size.height)
        nodes.append(.shape(.init(.rect(.init(plate)), fill: .color(colors.color(.background, opacity: 0.8)), element: element)))
        text(key, .legendLabel, .label, x: center.x, top: plate.y, anchor: .center, element: element)
    }

    /// The numbers at the ends of the bars belong to them.
    private mutating func values(_ finished: FinishedPanel, _ t: PlotTransform, _ marks: [Mark], hasGrid: Bool) {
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
            let mark = marks.first { $0.box.grown(0.5).contains(PlanRect(x: foot.x, y: foot.y, width: 0, height: 0)) }?.id
            let top = center.y - size.height / 2
            if let plate = colors.plate(end.role) ?? (hasGrid && end.role == .label ? colors.color(.background) : nil) {
                nodes.append(.shape(.init(.rect(.init(x: center.x - size.width / 2, y: top, width: size.width, height: size.height)), fill: .color(plate), element: mark)))
            }
            text(end.text, .axisLabel, end.role, x: center.x, top: top, anchor: .center, element: mark)
        }
    }

    private mutating func legendElements(_ marks: [Mark]) {
        for entry in plan.finishedLegend(finish, keepsDashes: options.redundancyKeys) {
            elements.append(DiagramElement(.init("legend", entry.label), role: "legend", label: entry.label, related: marks.filter { $0.role == entry.paint.role }.map(\.id)))
        }
    }

    // MARK: Annotations

    private mutating func valueLines(_ finished: FinishedPanel, _ t: PlotTransform) {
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

    private mutating func changes(_ finished: FinishedPanel, _ t: PlotTransform) {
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

    private func names(_ end: Change.End) -> [String] {
        let place = switch end.place { case .category(let name): name; case .number(let value): plan.numberFormat.exact(value) }
        return [place] + [end.part].compactMap(\.self)
    }

    // MARK: Drawing

    private static func commands(_ points: [PlanPoint]) -> [SceneOutline.Command] { points.enumerated().map { $0 == 0 ? .move(.init($1)) : .line(.init($1)) } }

    private mutating func stroke(_ points: [PlanPoint], _ role: ColorRole, opacity: Double = 1, width: Double, dash: [Double] = [], element: DiagramElementID? = nil) {
        nodes.append(.shape(.init(.path(Self.commands(points)), stroke: .init(colors.color(role, opacity: opacity), width: width, dash: dash), element: element)))
    }

    private mutating func fill(_ points: [PlanPoint], _ color: DiagramColor, element: DiagramElementID? = nil) {
        nodes.append(.shape(.init(.path(Self.commands(points) + [.close]), fill: .color(color), element: element)))
    }

    private mutating func text(_ text: AxisLayout.Text) {
        guard text.isUpright else {
            let anchor: SceneText.Anchor = switch text.anchor { case .left: .left; case .center: .center; case .right: .right }
            self.text(text.string, text.role, text.color, x: text.x, top: text.top, anchor: anchor, scale: text.scale)
            return
        }
        // The line runs down, with its baseline on the left.
        let face = typefaces[text.role]
        line(text.string, text.role, text.color, at: .init(x: text.x - (face.baseline - face.lineHeight / 2) * text.scale, y: text.top), .left, scale: text.scale, rotation: 90)
    }

    private mutating func text(_ string: String, _ role: TextRole, _ color: ColorRole, x: Double, top: Double, anchor: SceneText.Anchor = .left, scale: Double = 1, element: DiagramElementID? = nil) {
        let face = typefaces[role]
        for (i, own) in string.split(separator: "\n", omittingEmptySubsequences: false).enumerated() where !own.isEmpty {
            line(String(own), role, color, at: .init(x: x, y: top + (Double(i) * face.lineHeight + face.baseline) * scale), anchor, scale: scale, element: element)
        }
    }

    private mutating func line(_ string: String, _ role: TextRole, _ color: ColorRole, at position: ScenePoint, _ anchor: SceneText.Anchor, scale: Double = 1, rotation: Double = 0, element: DiagramElementID? = nil) {
        let face = typefaces[role]
        // Roles with the same font share it.
        let name = fonts.first { $0.value == face.font }?.key ?? role.rawValue
        fonts[name] = face.font
        var text = SceneText(string, at: position, anchor: anchor, font: name, size: face.size * scale, width: face.width(string) * scale, color: colors.color(color), element: element)
        (text.tracking, text.rotation) = (face.tracking * scale, rotation)
        nodes.append(.text(text))
    }
}

extension Layer {
    fileprivate var isRules: Bool { if case .rules = self { true } else { false } }
}

extension ScenePoint {
    init(_ point: PlanPoint) { self.init(x: point.x, y: point.y) }
}

extension SceneRect {
    init(_ rect: PlanRect) { self.init(x: rect.x, y: rect.y, width: rect.width, height: rect.height) }
}
