// SPDX-License-Identifier: Apache-2.0

/// How far a drawing goes beyond the plain plan so that it reads faster. A finish never moves a mark off its value:
/// it writes names and values beside the marks, leaves out what they replace, and shortens axes that run past the data.
public struct ChartFinish: Hashable, Sendable, Codable {
    public enum Labels: String, Hashable, Sendable, Codable {
        case never
        /// Only where every one of them fits. Otherwise the axis or the legend stays.
        case whenReadable
    }
    /// The colour of text on a filled mark that stands for a category or a single measure.
    public enum FillText: String, Hashable, Sendable, Codable {
        /// Label or background colour, whichever has more contrast.
        case strongest
        /// White from a contrast of 3 on, as on Apple's blue. Otherwise the strongest.
        case white
    }
    /// Values at the ends of bars, totals over stacks. Values replace the value axis.
    public var valueLabels: Labels
    /// Names at the ends of lines and areas. They replace the legend and the dashes.
    public var seriesNames: Labels
    public var fillText: FillText
    /// Numbers on axes and units have the quiet colour, bars stand square on their baseline, lines are stronger,
    /// and an axis with lines or areas ends with the data.
    public var refinesMarks: Bool
    /// What a style wants for the values of bars and their grid. `nil` leaves it to the finish and the room.
    package var values: ValuePlacement?, grid: GridDensity?

    public init(valueLabels: Labels = .never, seriesNames: Labels = .never, fillText: FillText = .strongest, refinesMarks: Bool = false) {
        (self.valueLabels, self.seriesNames, self.fillText, self.refinesMarks) = (valueLabels, seriesNames, fillText, refinesMarks)
    }
    /// The plan as it is.
    public static let plain = ChartFinish()
    public static let refined = ChartFinish(valueLabels: .whenReadable, seriesNames: .whenReadable, fillText: .white, refinesMarks: true)
}

/// A panel as a finish draws it in one size.
public struct FinishedPanel: Hashable, Sendable {
    /// Text beside the end of a mark, in the room that the finish made for it inside the plot.
    public struct End: Hashable, Sendable {
        public enum Side: String, Hashable, Sendable { case leading, trailing, above, below, center }
        public var text: String
        public var x: PlanValue
        public var y: PlanValue
        public var side: Side
        /// From the middle of a category, in parts of its band. Subgroups stand beside each other.
        public var shift = 0.0
        /// The colour of the mark that the text names, or the label colour.
        public var role: ColorRole

        init(text: String, x: PlanValue, y: PlanValue, side: Side, shift: Double = 0, role: ColorRole = .label) {
            (self.text, self.x, self.y, self.side, self.shift, self.role) = (text, x, y, side, shift, role)
        }
    }
    public var panel: Panel
    /// Written above the plot, because the axis that said it is gone.
    public var caption: String?
    public var values: [End] = []
    /// Names of series. They may move along the edge of the plot so that none covers another.
    public var names: [End] = []
    /// Long names under the plot, broken into lines or replaced by the number of a footnote. Without an entry a name stands as it is.
    public var lines: [String: String] = [:]
    /// Written below the plot: the numbered names that had no room under their marks.
    public var footnote: String?
    /// Names that even four lines cannot hold. They end with an ellipsis.
    public var cutNames: [String] = []
    /// Where horizontal lines of the grid stop, in units of the x axis. `nil` is the end of the plot.
    public var gridEnd: Double?
    /// Fainter lines between those of the value axis, in its units.
    package var minorGrid: [Double] = []

    /// The numbers below or beside the plot, and the room that they take. Without room there is no table.
    public var table: DataTable?
    public var tableRoom: TableRoom?

    /// How far the marks reach beyond the places of `values`, in points.
    public var markRadius = 0.0

    init(_ panel: Panel) { self.panel = panel }
}

extension ChartPlan {
    public typealias Measure = (_ text: String, _ role: TextRole) -> (width: Double, height: Double)
    /// Between a mark and its value, and between the end of a line and its name.
    package static let endGap = 6.0

    /// The names that stand at the ends of lines or areas instead of in the legend, or an empty list.
    /// That works for one panel with up to eight series that all reach its last tenth, and with names that leave most of the width to the lines.
    public func namesAtEnds(_ finish: ChartFinish, width: Double, measure: Measure) -> [String] {
        finish.refinesMarks ? refinedPlan.endNames(finish, width: width, measure: measure) : endNames(finish, width: width, measure: measure)
    }

    private func endNames(_ finish: ChartFinish, width: Double, measure: Measure) -> [String] {
        // Lines and the areas between them end at the same places, so their names would only pile up there.
        guard selector != "sample-populations/model-diagnostic/empirical-theoretical-density" else { return [] }
        let fills = legend.filter { $0.swatch == .fill }.count
        guard fills == 0 || fills == legend.count else { return [] }
        guard finish.seriesNames == .whenReadable, panels.count == 1, (2...8).contains(legend.count) else { return [] }
        // Names need room at the end of a scale of numbers, and a second scale stands there.
        guard panels[0].trailing == nil, case .number = panels[0].x.scale else { return [] }
        if hasPeaks {
            var panel = panels[0]
            if finish.refinesMarks { panel.trimAxis(numberFormat, among: panels) }
            return peakNames(panel, width: width - namesBeside(panel, width: width, measure: measure), measure: measure).map(\.text)
        }
        let ends = seriesEnds(panels[0])
        let last = ends.values.map(\.x).max() ?? 0, first = panels[0].firstCoordinate ?? last
        guard ends.count == legend.count, ends.values.allSatisfy({ last - $0.x <= (last - first) * 0.1 }) else { return [] }
        guard nameRoom(measure) < width * 0.4 else { return [] }
        return legend.map(\.label)
    }

    /// The plan with the changes that need no size.
    private var refinedPlan: ChartPlan { refinedSeries.refinedSamples.refinedGrids }

    private func nameRoom(_ measure: Measure) -> Double {
        (legend.map { measure($0.label, .legendLabel).width }.max() ?? 0) + Self.endGap + 4
    }

    /// The last point of every series in the legend, for areas in the middle of their band.
    private func seriesEnds(_ panel: Panel) -> [String: PlanPoint] {
        var out: [String: PlanPoint] = [:]
        for entry in legend {
            for layer in panel.layers {
                switch layer {
                case .lines(let lines):
                    guard case .line = entry.swatch else { continue }
                    for p in lines.filter({ $0.paint.role == entry.paint.role }).compactMap(\.points.last) where p.x >= out[entry.label]?.x ?? -.infinity { out[entry.label] = p }
                case .areas(let areas):
                    guard case .fill = entry.swatch else { continue }
                    for s in areas.filter({ $0.paint.role == entry.paint.role }).compactMap(\.samples.last) where s.x >= out[entry.label]?.x ?? -.infinity {
                        out[entry.label] = PlanPoint(s.x, (s.low + s.high) / 2)
                    }
                default: continue
                }
            }
        }
        return out
    }

    /// Whether the data table fits a panel of this size, or `nil` for a plan without one.
    public func tableFit(_ finish: ChartFinish, width: Double, height: Double, measure: Measure) -> TableFit? {
        dataTable.map { fit($0, finish, width: width, height: height, keepsDashes: false, measure: measure).fit }
    }

    /// The entries of the legend that the data table does not show.
    public func legendBesideTable(_ legend: [LegendEntry]) -> [LegendEntry] {
        let shown = Set(dataTable?.lines.compactMap(\.legend) ?? [])
        return legend.enumerated().filter { !shown.contains($0.offset) }.map(\.element)
    }

    private func fit(_ table: DataTable, _ finish: ChartFinish, width: Double, height: Double, keepsDashes: Bool, measure: Measure) -> (fit: TableFit, panel: FinishedPanel) {
        var out = (finish.refinesMarks ? refinedPlan : self).drawn(0, finish.withTable(table), width: width, height: height, keepsDashes: keepsDashes, measure: measure)
        out.giveWay(to: table, finish) { labelledMarks($0, measure: measure) }
        let line = measure("0", .axisLabel).height, panel = out.panel
        // Titles and the names of an axis that stays.
        let rows = (out.caption == nil ? 0 : line + 4) + (panel.y.hidden || panel.y.title.isEmpty ? 0 : line + 4) + (panel.x.hidden ? 0 : line + 7 + (panel.x.title.isEmpty ? 0 : line + 4))
        let fit = TableLayout.fit(table, panel, legend: finishedLegend(finish), width: width, height: height, axis: { namesBeside(panel, width: $0, measure: measure) }, rows: rows, measure: measure)
        return (fit, out)
    }

    /// Arrows, lines at a value, the values of cut marks and numbers above the columns of a waterfall need the size of the panel, also in the
    /// plain finish, because the plot makes room for them. Everything else in the plain finish is the same in every size.
    public func makesRoom(_ index: Int) -> Bool {
        let panel = panels[index]
        return panel.changes != nil || panel.valueLines != nil || panel.valueBreak != nil || selector.hasPrefix("indexed-series/waterfall/") && panel.layers.contains { layer in
            if case .labels(let labels) = layer { labels.contains { $0.anchor == .above } } else { false }
        }
    }

    /// One panel in a frame of `width` by `height` points. The data table is left out where it does not fit.
    /// A drawing that has asked ``tableFit(_:width:height:measure:)`` for the whole picture says the answer with `showsTable`.
    public func finished(_ index: Int, _ finish: ChartFinish, width: Double, height: Double, keepsDashes: Bool = false, showsTable: Bool? = nil, measure: Measure) -> FinishedPanel {
        if showsTable != false, let dataTable, case let (fit, first) = fit(dataTable, finish, width: width, height: height, keepsDashes: keepsDashes, measure: measure), let room = showsTable == true ? fit.roomInWidth : fit.room {
            // The marks get the rest of the size.
            let beside = namesBeside(first.panel, width: width, measure: measure)
            let inner = (width: width - (room.leading - beside) - room.trailing, height: height - room.top - room.bottom)
            var out = (finish.refinesMarks ? refinedPlan : self).drawn(index, finish.withTable(dataTable), width: inner.width, height: inner.height, keepsDashes: keepsDashes, measure: measure)
            out.giveWay(to: dataTable, finish) { labelledMarks($0, measure: measure) }
            (out.table, out.tableRoom) = (dataTable, room)
            // A table beside the marks has the number of a cut mark in the same row.
            if !(dataTable.isBeside && dataTable.repeatsLabels) { out.writeBrokenValues(numberFormat, width: inner.width, height: inner.height, measure: measure) }
            if selector.hasPrefix("indexed-series/waterfall/") { out.makeRoomAboveColumns(height: inner.height, measure: measure) }
            if out.panel.valueLines != nil { out.makeRoomForValueLines(width: inner.width, height: inner.height, beside: beside, measure: measure) }
            if out.panel.changes != nil { out.makeRoomForChanges(width: inner.width, height: inner.height, beside: beside, measure: measure) }
            return out
        }
        var out = (finish.refinesMarks ? refinedPlan : self).drawn(index, finish, width: width, height: height, keepsDashes: keepsDashes, measure: measure)
        out.writeBrokenValues(numberFormat, width: width, height: height, measure: measure)
        if selector.hasPrefix("indexed-series/waterfall/") { out.makeRoomAboveColumns(height: height, measure: measure) }
        if out.panel.valueLines != nil {
            out.makeRoomForValueLines(width: width, height: height, beside: namesBeside(out.panel, width: width, measure: measure), measure: measure)
        }
        if out.panel.changes != nil {
            out.makeRoomForChanges(width: width, height: height, beside: namesBeside(out.panel, width: width, measure: measure), measure: measure)
        }
        return out
    }

    private func drawn(_ index: Int, _ finish: ChartFinish, width: Double, height: Double, keepsDashes: Bool, measure: Measure) -> FinishedPanel {
        var out = FinishedPanel(panels[index])
        guard finish != .plain else { return out }
        let names = endNames(finish, width: width, measure: measure)
        out.coarsenGrid(finish, numberFormat)
        if finish.refinesMarks {
            // Panels with one scale keep one scale.
            out.panel.trimAxis(numberFormat, among: panels.filter { $0.x.scale == panels[index].x.scale })
            out.panel.refineMarks(plainLines: (!names.isEmpty || drawsSolid) && !keepsDashes, keepsDots: keepsDots, endsAll: selector == "indexed-series/line/seasonal-cycle-plot")
            out.panel.showLinesOnEdges()
            out.panel.refineFrontBars()
            if ["indexed-series/funnel/", "indexed-series/waterfall/", "indexed-series/bar/"].contains(where: selector.hasPrefix) { out.panel.groupLabels(numberFormat) }
            if selector.hasPrefix("keyed-measures/dot/") { out.panel.refineDots() }
            out.panel.x.groupDigits(numberFormat)
            out.panel.y.groupDigits(numberFormat)
            out.panel.trailing?.groupDigits(numberFormat)
        }
        if finish.refinesMarks, selector.hasPrefix("indexed-series/waterfall/") { out.panel.liftLabels(height: height, measure: measure) }
        let beside = namesBeside(out.panel, width: width, measure: measure)
        if hasPeaks {
            if !names.isEmpty, case .number(let low, let high) = out.panel.y.scale {
                out.values = peakNames(out.panel, width: width - beside, measure: measure)
                // Room over the highest curve for a line of text.
                let tops = out.values.compactMap { if case .number(let top) = $0.y { top } else { nil } }, line = measure("0", .axisLabel).height
                let plot = max(1, height - 3 * line)
                out.panel.y.scale = .number(lower: low, upper: max(high, low + ((tops.max() ?? high) - low) * plot / max(1, plot - line - Self.endGap)))
            }
        } else if !names.isEmpty {
            let ends = seriesEnds(panels[index]), room = nameRoom(measure)
            out.names = legend.compactMap { entry in ends[entry.label].map { .init(text: entry.label, x: .number($0.x), y: .number($0.y), side: .trailing, role: entry.paint.role) } }
            if case .number(let low, let high) = out.panel.x.scale {
                out.gridEnd = high
                out.panel.x.scale = .number(lower: low, upper: high + room * (high - low) / max(1, width - beside - room))
                out.panel.endRules(low, high)
            }
        }
        if finish.seriesNames == .whenReadable, !keepsDashes { moveRankNames(&out, width: width, beside: beside, measure: measure) }
        if finish.refinesMarks {
            fillStacks(&out, width: width - beside, height: height, measure: measure)
            stepNames(&out, width: width, height: height, measure: measure)
            fitMeasures(&out, width: width, height: height, beside: beside, measure: measure)
            out.panel.fitSmall(height: height, line: measure("0", .axisLabel).height)
        }
        if finish.writesValues { labelSlopes(&out, width: width, height: height, measure: measure) }
        if finish.refinesMarks, !out.panel.x.hidden, case .category(let categories) = out.panel.x.scale {
            let role = out.panel.x.role, band = (width - beside) / Double(max(1, categories.count)) - 8
            if band >= 56, categories.contains(where: { measure($0, role).width > band + 2 }) {
                for name in categories {
                    let (text, whole) = TextLines.broken(name, width: band, most: 4) { measure($0, role).width }
                    out.lines[name] = text
                    if !whole { out.cutNames.append(name) }
                }
            }
        }
        if finish.writesValues { labelMarks(&out, finish, index: index, width: width, height: height, beside: beside, measure: measure) }
        if finish.refinesMarks, let subject, !nameRings(&out, width: width, height: height, measure: measure) {
            out.caption = [out.caption, subject].compactMap { $0 }.joined(separator: " · ")
        }
        out.finishGrid(finish)
        return out
    }

    /// The marks of a panel whose values can stand at their ends.
    fileprivate struct LabelledMarks {
        enum Kind: Hashable {
            /// Bars from zero, alone, as subgroups, or to both sides.
            case bars
            /// The total stands at the end. The axis stays, because it measures the pieces.
            case stacks
            /// Dots need no zero.
            case dots
        }
        struct Value {
            var place: PlanValue
            var value: Double
            var text: String
            var shift = 0.0
            var size: (width: Double, height: Double)
            /// Part of the length across the values that belongs to this mark.
            var share: Double
            /// On the side of the smaller values.
            var before: Bool
            /// The fill under a number inside the mark. Without one it stands outside.
            var fill: ColorRole?
        }
        var kind: Kind
        var horizontal: Bool
        var axis: Axis
        var values: [Value]
        var line: Double { values.map(\.size.height).max() ?? 0 }
        func room(_ before: Bool) -> Double {
            let own = values.filter { $0.before == before }.map { horizontal ? $0.size.width : $0.size.height }
            return own.max().map { $0 + ChartPlan.endGap + (kind == .dots ? ChartPlan.dotRadius : 0) } ?? 0
        }
        func fits(width: Double, height: Double, beside: Double) -> Bool {
            let across = horizontal ? height - 2 * line : width - beside
            return values.allSatisfy { horizontal ? $0.size.height <= $0.share * across * 1.05 : $0.size.width + 4 <= $0.share * across }
        }
    }
    /// The radius of dots that stand for one category.
    static let dotRadius = 5.0
    /// Swift Charts gives the subgroups of a category this part of its band.
    static let groupSpan = 0.7

    private func labelledMarks(_ panel: Panel, measure: Measure) -> LabelledMarks? {
        if selector.hasPrefix("keyed-measures/dot/") { return labelledDots(panel, measure: measure) }
        if selector == "indexed-series/bar/temporal-period-column" { return labelledPeriods(panel, measure: measure) }
        guard let (bars, horizontal) = panel.barsAlone else { return nil }
        let axis = horizontal ? panel.x : panel.y
        guard case .category(let categories) = (horizontal ? panel.y : panel.x).scale, case .number = axis.scale, !axis.measuresShares else { return nil }
        guard bars.allSatisfy({ $0.width == bars[0].width }) else { return nil }
        let share = 1 / Double(max(1, categories.count)), fromZero = bars.allSatisfy { $0.start == 0 }
        // An axis to both sides may write its numbers without a sign.
        let signs = axis.ticks.allSatisfy { $0.value >= 0 || $0.label.first.map { !$0.isNumber } ?? true }
        func value(_ bar: Layer.Bar, _ number: Double, sum: Bool = false, shift: Double = 0, share: Double) -> LabelledMarks.Value {
            // A sum has no more digits than its parts need; `string` rounds the rest away.
            let real = panel.valueBreak?.value(number) ?? number, shown = signs ? real : abs(real), text = numberFormat.grouped(sum ? numberFormat.string(shown) : numberFormat.exact(shown))
            return .init(place: .category(bar.category), value: number, text: text, shift: shift, size: measure(text, .axisLabel), share: share, before: number < 0,
                         fill: panel.valueBreak?.crosses(bar.start, bar.end) == true || bar.paint.opacity < 1 ? nil : bar.paint.role)
        }
        func marks(_ kind: LabelledMarks.Kind, _ values: [LabelledMarks.Value]) -> LabelledMarks { .init(kind: kind, horizontal: horizontal, axis: axis, values: values) }

        let groups = bars.reduce(into: [String]()) { if let name = $1.dodge, !$0.contains(name) { $0.append(name) } }
        if !groups.isEmpty {
            guard fromZero, bars.allSatisfy({ $0.dodge != nil }), Set(bars.map { [$0.category, $0.dodge ?? ""] }).count == bars.count else { return nil }
            let slot = Self.groupSpan / Double(groups.count)
            return marks(.bars, bars.map { bar in
                value(bar, bar.end, shift: (Double(groups.firstIndex(of: bar.dodge ?? "") ?? 0) + 0.5) * slot - Self.groupSpan / 2, share: slot * share)
            })
        }
        // One bar for every category, or one to each side.
        if fromZero, Set(bars.map { "\($0.end < 0) \($0.category)" }).count == bars.count { return marks(.bars, bars.map { value($0, $0.end, share: share) }) }
        guard bars.allSatisfy({ $0.start >= 0 && $0.end >= $0.start }), bars.contains(where: { $0.start == 0 }) else { return nil }
        var ends: [Layer.Bar] = []
        for bar in bars {
            if let i = ends.firstIndex(where: { $0.category == bar.category }) { if bar.end > ends[i].end { ends[i] = bar } } else { ends.append(bar) }
        }
        return marks(.stacks, ends.map { value($0, $0.end, sum: true, share: share) })
    }

    /// One dot or two for every category.
    private func labelledDots(_ panel: Panel, measure: Measure) -> LabelledMarks? {
        guard let points = panel.dotsAlone else { return nil }
        let horizontal = if case .category = panel.y.scale { true } else { false }, axis = horizontal ? panel.x : panel.y
        guard case .number = axis.scale, case .category(let categories) = (horizontal ? panel.y : panel.x).scale else { return nil }
        var values: [LabelledMarks.Value] = []
        for name in categories {
            let own = points.compactMap { point -> Double? in
                guard case .number(let v) = horizontal ? point.x : point.y, case .category(name) = horizontal ? point.y : point.x else { return nil }
                return v
            }.sorted()
            for (i, v) in Set(own).sorted().enumerated() {
                let text = numberFormat.grouped(numberFormat.exact(v))
                values.append(.init(place: .category(name), value: v, text: text, size: measure(text, .axisLabel), share: 1 / Double(categories.count), before: i == 0 && Set(own).count == 2))
            }
        }
        return .init(kind: .dots, horizontal: horizontal, axis: axis, values: values)
    }

    /// Columns as wide as their time.
    private func labelledPeriods(_ panel: Panel, measure: Measure) -> LabelledMarks? {
        guard case .number(let a, let b) = panel.x.scale, case .number = panel.y.scale else { return nil }
        let blocks = panel.layers.flatMap { if case .blocks(let blocks) = $0 { blocks } else { [Layer.Block]() } }
        guard !blocks.isEmpty, blocks.allSatisfy({ $0.y1 == 0 }) else { return nil }
        return .init(kind: .bars, horizontal: false, axis: panel.y, values: blocks.map { block in
            let text = numberFormat.grouped(numberFormat.exact(panel.valueBreak?.value(block.y2) ?? block.y2))
            return .init(place: .number((block.x1 + block.x2) / 2), value: block.y2, text: text, size: measure(text, .axisLabel), share: abs(block.x2 - block.x1) / (b - a), before: block.y2 < 0)
        })
    }

    private func labelMarks(_ out: inout FinishedPanel, _ finish: ChartFinish, index: Int, width: Double, height: Double, beside own: Double, measure: Measure) {
        if labelShares(&out, finish, index: index, width: width, height: height, beside: own, measure: measure) { return }
        guard let mine = labelledMarks(out.panel, measure: measure) else { return }
        let horizontal = mine.horizontal
        // Panels with one scale keep one scale, or the same length would stand for different values. All of them lose the axis, or none.
        var family = [mine], beside = own
        for (i, panel) in panels.enumerated() where i != index {
            guard (horizontal ? panel.x : panel.y).scale == (horizontal ? panels[index].x : panels[index].y).scale else { continue }
            guard let other = labelledMarks(panel, measure: measure), other.horizontal == horizontal, other.kind == mine.kind else { return }
            family.append(other)
            beside = max(beside, namesBeside(panel, width: width, measure: measure))
        }
        guard family.allSatisfy({ $0.fits(width: width, height: height, beside: beside) }), case .number(let first, let last) = mine.axis.scale else { return }

        let axis = mine.axis, all = family.flatMap { $0.values.map(\.value) }, line = family.map(\.line).max() ?? 0
        var low = min(0, all.min() ?? 0), high = max(0, all.max() ?? 0)
        if mine.kind == .dots { (low, high) = (min(first, all.min() ?? first), all.max() ?? last) }
        guard high > low else { return }
        if mine.kind == .bars, finish.insistsOnGrid || (finish.values ?? .outsideEnd) != .outsideEnd {
            placeValues(&out, mine, finish, low: finish.insistsOnGrid ? min(first, low) : low, high: finish.insistsOnGrid ? max(last, high) : high, width: width, height: height, beside: beside)
            return
        }
        // Names of categories stand at the side of the smaller values.
        var before = family.map { $0.room(true) }.max() ?? 0
        let after = family.map { $0.room(false) }.max() ?? 0
        if horizontal, before > 0 { before += 8 }
        let length = max(1, (horizontal ? width - beside : height - 2 * line) - before - after)
        let unit = (high - low) / length
        out.values = mine.values.map { item in
            let side: FinishedPanel.End.Side = horizontal ? (item.before ? .leading : .trailing) : (item.before ? .below : .above), value = PlanValue.number(item.value)
            return .init(text: item.text, x: horizontal ? value : item.place, y: horizontal ? item.place : value, side: side, shift: item.shift)
        }
        if mine.kind == .dots { out.markRadius = Self.dotRadius }
        var plain = axis
        switch mine.kind {
        case .stacks:
            let across = horizontal ? width - beside : height - 2 * line
            plain.scale = .number(lower: first, upper: max(last, high + after * (high - first) / max(1, across - after)))
            if let wanted = finish.values, wanted != .outsideEnd, case .number(let a, let b) = plain.scale {
                // The pieces get their numbers, and the total stays over them. While a piece is too small for its number, the axis stays.
                let bands = horizontal ? height - 2 * line : width - beside, pieces = pieceValues(out.panel, unit: across / (b - a), across: bands, measure: measure)
                out.values += pieces.values
                if pieces.isComplete, !finish.insistsOnGrid {
                    (plain.hidden, plain.grid) = (true, false)
                    out.caption = axis.title.isEmpty ? nil : axis.title
                }
            }
        case .bars, .dots:
            // Dots keep the lower end of their axis when the values beside them fit there.
            let lower = mine.kind == .dots ? min(low, (all.min() ?? low) - before * unit) : low - before * unit
            plain.scale = .number(lower: lower, upper: high + after * unit)
            (plain.hidden, plain.grid) = (true, false)
            out.caption = axis.title.isEmpty ? nil : axis.title
        }
        if horizontal { out.panel.x = plain } else { out.panel.y = plain }
        if mine.kind == .dots, horizontal, case .category(let names) = out.panel.y.scale {
            // Without the grid a faint line leads from the name to its dot.
            out.panel.layers.insert(.rules(names.map { Layer.Rule(direction: .horizontal, at: .category($0), paint: Paint(.stroke), stroke: .hairline) }), at: 0)
        }
    }

    /// The numbers of the pieces of a stack, in the middle of each.
    private func pieceValues(_ panel: Panel, unit: Double, across: Double, measure: Measure) -> (values: [FinishedPanel.End], isComplete: Bool) {
        guard let (bars, horizontal) = panel.barsAlone, case .category(let names) = (horizontal ? panel.y : panel.x).scale else { return ([], false) }
        var out: [FinishedPanel.End] = [], isComplete = true
        for bar in bars where bar.end != bar.start {
            let size: (width: Double, height: Double), text = numberFormat.grouped(numberFormat.string(bar.end - bar.start))
            size = measure(text, .axisLabel)
            let thick = if case .ratio(let r) = bar.width { across * r / Double(names.count) } else { 0.0 }, long = abs(bar.end - bar.start) * unit
            guard panel.valueBreak?.crosses(bar.start, bar.end) != true, horizontal ? size.width + 6 <= long && size.height * 0.9 <= thick : size.width + 2 <= thick && size.height <= long else { isComplete = false; continue }
            let middle = PlanValue.number((bar.start + bar.end) / 2), name = PlanValue.category(bar.category)
            out.append(.init(text: text, x: horizontal ? middle : name, y: horizontal ? name : middle, side: .center, role: .contrast(on: bar.paint.role)))
        }
        return (out, isComplete)
    }

    /// Numbers inside the bars, or beside a grid that stays.
    private func placeValues(_ out: inout FinishedPanel, _ marks: LabelledMarks, _ finish: ChartFinish, low: Double, high: Double, width: Double, height: Double, beside: Double) {
        let horizontal = marks.horizontal, wanted = finish.values ?? .outsideEnd
        let across = horizontal ? height - 2 * marks.line : width - beside, length = horizontal ? width - beside : height - 2 * marks.line
        let room = ValueRoom(marks.values.map { item in
            // A bar takes at least this part of its share. Above and below the letters a line of text is empty.
            let thick = item.share * across * Self.groupSpan
            return .init(value: item.value, long: horizontal ? item.size.width : item.size.height, wide: horizontal ? item.size.height * 0.9 : item.size.width + 2, thick: thick, canHold: item.fill != nil)
        }, wanted, low: low, high: high, length: length)
        out.values = zip(marks.values, room.isInside).map { item, isInside in
            let outward: FinishedPanel.End.Side = horizontal ? (item.before ? .leading : .trailing) : (item.before ? .below : .above)
            let inward: FinishedPanel.End.Side = horizontal ? (item.before ? .trailing : .leading) : (item.before ? .above : .below)
            let (value, side): (Double, FinishedPanel.End.Side) = switch isInside ? wanted : .outsideEnd {
            case .outsideEnd, .hidden: (item.value, outward)
            case .insideEnd: (item.value, inward)
            case .center: (item.value / 2, .center)
            case .insideStart: (0, outward)
            }
            return .init(text: item.text, x: horizontal ? .number(value) : item.place, y: horizontal ? item.place : .number(value), side: side, shift: item.shift,
                         role: isInside ? item.fill.map { .contrast(on: $0) } ?? .label : .label)
        }
        var axis = marks.axis
        axis.scale = .number(lower: room.lower, upper: room.upper)
        if !finish.insistsOnGrid {
            (axis.hidden, axis.grid) = (true, false)
            out.caption = axis.title.isEmpty ? nil : axis.title
        }
        if horizontal { out.panel.x = axis } else { out.panel.y = axis }
    }

    /// Shares stand inside their pieces when every piece has room for its number.
    private func labelShares(_ out: inout FinishedPanel, _ finish: ChartFinish, index: Int, width: Double, height: Double, beside own: Double, measure: Measure) -> Bool {
        func pieces(_ panel: Panel, _ beside: Double) -> [FinishedPanel.End]? {
            guard let (bars, horizontal) = panel.barsAlone, (horizontal ? panel.x : panel.y).measuresShares, bars.allSatisfy({ $0.dodge == nil && $0.end >= $0.start }),
                  case .number(let a, let b) = (horizontal ? panel.x : panel.y).scale, case .category(let names) = (horizontal ? panel.y : panel.x).scale else { return nil }
            // The scale of an axis goes from 0 to 1, that of a percentage from 0 to 100.
            let hundred = b <= 1.5 ? 100.0 : 1, line = measure("0 %", .axisLabel).height
            let along = (horizontal ? width - beside : height - 2 * line) / (b - a), across = (horizontal ? height - 2 * line : width - beside) / Double(max(1, names.count))
            var out: [FinishedPanel.End] = []
            for bar in bars where bar.end > bar.start {
                let text = numberFormat.exact(((bar.end - bar.start) * hundred).rounded()) + " %", size = measure(text, .axisLabel)
                let thick = if case .ratio(let r) = bar.width { across * r } else { across }
                let room = horizontal ? ((bar.end - bar.start) * along, thick) : (thick, (bar.end - bar.start) * along)
                guard size.width + 6 <= room.0, size.height <= room.1 else { return nil }
                let middle = PlanValue.number((bar.start + bar.end) / 2), name = PlanValue.category(bar.category)
                out.append(.init(text: text, x: horizontal ? middle : name, y: horizontal ? name : middle, side: .center, role: .contrast(on: bar.paint.role)))
            }
            return out
        }
        guard let mine = pieces(out.panel, own), panels.allSatisfy({ pieces($0, namesBeside($0, width: width, measure: measure)) != nil }) else { return false }
        out.values = mine
        if finish.insistsOnGrid { return true }
        if out.panel.x.measuresShares {
            out.caption = out.panel.x.title.isEmpty ? nil : out.panel.x.title
            (out.panel.x.hidden, out.panel.x.grid) = (true, false)
        } else {
            out.caption = out.panel.y.title.isEmpty ? nil : out.panel.y.title
            (out.panel.y.hidden, out.panel.y.grid) = (true, false)
        }
        return true
    }

    /// Of marks that cover each other, the narrow ones in front are solid. The legend shows them as they are drawn.
    /// With `keepsDashes` series differ in more than their colour.
    public func finishedLegend(_ finish: ChartFinish, keepsDashes: Bool = false) -> [LegendEntry] {
        guard finish.refinesMarks else { return legend }
        let legend = countSeats(refinedPlan.legend)
        let solid = Set(panels.flatMap(\.frontBars))
        return legend.map { entry in
            var entry = entry
            if solid.contains(entry.paint.role) { entry.paint.opacity = 1 }
            if drawsSolid, !keepsDashes, case .line(var stroke) = entry.swatch {
                stroke.dash = []
                entry.swatch = .line(stroke)
            }
            return entry
        }
    }

    /// What the names on the y axis take of the width.
    private func namesBeside(_ panel: Panel, width: Double, measure: Measure) -> Double {
        let right = panel.trailing.map { axis in (axis.ticks.map { measure($0.label, axis.role).width }.max() ?? 0) + 7 } ?? 0
        guard !panel.y.hidden else { return right }
        let texts: [String] = if case .category(let names) = panel.y.scale { names } else { panel.y.ticks.map(\.label) }
        return min(width * 0.35, (texts.map { measure($0, panel.y.role).width }.max() ?? 0) + 1) + 6 + right
    }
}

extension ChartFinish {
    /// The table has the names of the series and, apart from shares, the numbers.
    fileprivate func withTable(_ table: DataTable) -> ChartFinish {
        var out = self
        out.seriesNames = .never
        if table.repeatsLabels, !insistsOnValues { (out.valueLabels, out.values) = (.never, nil) }
        return out
    }
}

extension FinishedPanel {
    /// Leaves out what the table says: the names below the plot, the numbers at the marks and the axis that they replace.
    fileprivate mutating func giveWay(to table: DataTable, _ finish: ChartFinish, marks: (Panel) -> ChartPlan.LabelledMarks?) {
        if !table.isBeside { (panel.x.hidden, lines, cutNames, footnote) = (true, [:], [], nil) }
        guard table.repeatsLabels, !finish.insistsOnValues else { return }
        values = []
        panel.layers = panel.layers.compactMap { layer in
            guard case .labels(let labels) = layer else { return layer }
            // The length of a mark with a cut is no measure, so its number stays above it.
            let kept = labels.filter { label in
                guard let axis = panel.valueBreak, case .category(let name) = label.x else { return false }
                return panel.layers.contains { if case .bars(let bars, false) = $0 { bars.contains { $0.category == name && axis.crosses($0.start, $0.end) } } else { false } }
            }
            return kept.isEmpty ? nil : .labels(kept)
        }
        guard !finish.insistsOnGrid else { return }
        let marks = marks(panel)
        var axis = table.isBeside ? panel.x : panel.y
        guard case .number(let first, let last) = axis.scale, marks != nil || axis.hidden || table.lines.contains(where: { $0.sum != nil }) else { return }
        if let marks, marks.kind != .dots {
            let all = marks.values.map(\.value), low = min(0, all.min() ?? 0), high = max(0, all.max() ?? 0)
            if high > low { axis.scale = .number(lower: max(first, low), upper: min(last, high)) }
        }
        caption = table.namesAxis || axis.title.isEmpty ? nil : axis.title
        (axis.hidden, axis.grid) = (true, false)
        if table.isBeside { panel.x = axis } else { panel.y = axis }
    }
}

extension Axis {
    fileprivate var measuresShares: Bool { ticks.contains { $0.label.contains("%") } }

    fileprivate mutating func groupDigits(_ format: ChartNumberFormat) {
        guard isQuantitative else { return }
        ticks = ticks.map { Tick($0.value, format.grouped($0.label)) }
    }
}

extension [PlanPoint] {
    /// The points on both sides of a step that is much longer than usual.
    fileprivate var besideGaps: [PlanPoint] {
        let steps = zip(self, dropFirst()).map { $1.x - $0.x }
        guard steps.count >= 4 else { return [] }
        let usual = steps.sorted()[steps.count / 2]
        return steps.indices.filter { steps[$0] > usual * 1.5 }.flatMap { [self[$0], self[$0 + 1]] }
    }
}

extension ChartNumberFormat {
    /// Separators between thousands from five digits on, so years stay as they are. A format with its own separators is left alone.
    public func grouped(_ text: String) -> String {
        guard groupingSeparator.isEmpty, !text.contains("e") else { return text }
        let digits = text.drop { !$0.isNumber }.prefix { $0.isNumber }
        guard digits.count >= 5 else { return text }
        var out = ""
        for (i, digit) in digits.enumerated() {
            if i > 0, (digits.count - i) % 3 == 0 { out += decimalSeparator == "." ? "," : "." }
            out.append(digit)
        }
        return text[..<digits.startIndex] + out + text[digits.endIndex...]
    }
}

public enum TextLines {
    /// Breaks a text between words, and a word that is too long at its own hyphen or with a new one. `whole` is false when the last line had to end early.
    public static func broken(_ text: String, width: Double, most: Int, splitsWords: Bool = true, measure: (String) -> Double) -> (text: String, whole: Bool) {
        let first = broken(text, width: width, most: most, splitsWords: splitsWords, bySyllables: true, measure: measure)
        // Lines that are filled to the last letter hold more.
        return first.whole || !splitsWords ? first : broken(text, width: width, most: most, splitsWords: true, bySyllables: false, measure: measure)
    }

    /// The last place among the first `most` letters where a syllable probably begins: at a single consonant before a vowel.
    /// That needs no dictionary and no language. Nil where a line would stay less than half full.
    private static func syllable(in word: [Character], most: Int) -> Int? {
        func plain(_ i: Int) -> String { String(word[i]).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }
        func isVowel(_ i: Int) -> Bool { "aeiouy".contains(plain(i)) }
        for i in stride(from: min(most + 2, word.count - 2), through: max(2, (most + 1) / 2), by: -1) where word[i].isLetter && !isVowel(i) && word[i + 1].isLetter && isVowel(i + 1) {
            // Letters that are one sound stay together.
            var start = i
            for sound in ["sch", "ch", "ck", "ph", "sh", "th"] where i + 1 >= sound.count && (i + 1 - sound.count...i).map(plain).joined() == sound { start = i + 1 - sound.count; break }
            // A short first syllable of the next part goes with it: "fahrts-gesellschaft", not "fahrtsge-sellschaft".
            for prefix in ["ver", "zer", "be", "ge"] where start - prefix.count >= max(2, (most + 1) / 2) && (start - prefix.count..<start).map(plain).joined() == prefix {
                start -= prefix.count
                break
            }
            if start <= most, start >= max(2, (most + 1) / 2), word[..<start].contains(where: \.isLetter) { return start }
        }
        return nil
    }

    private static func broken(_ text: String, width: Double, most: Int, splitsWords: Bool, bySyllables: Bool, measure: (String) -> Double) -> (text: String, whole: Bool) {
        var lines: [String] = [], line = "", whole = true
        for word in text.split(separator: " ").map(String.init) {
            if measure(line.isEmpty ? word : line + " " + word) <= width { line += (line.isEmpty ? "" : " ") + word; continue }
            if !line.isEmpty { lines.append(line) }
            line = word
            while splitsWords, measure(line) > width, line.count > 4 {
                let hyphens = line.indices.dropLast().filter { line[$0] == "-" }
                if let own = hyphens.last(where: { measure(String(line[...$0])) <= width }) {
                    lines.append(String(line[...own]))
                    line = String(line[line.index(after: own)...])
                    continue
                }
                // At least two letters stay together, also before the next hyphen.
                var head = max(2, (hyphens.first.map { line.distance(from: line.startIndex, to: $0) } ?? line.count) - 2)
                while head > 2, measure(line.prefix(head) + "-") > width { head -= 1 }
                if bySyllables, let start = syllable(in: Array(line), most: head) { head = start }
                lines.append(line.prefix(head) + "-")
                line = String(line.dropFirst(head))
            }
        }
        if !line.isEmpty { lines.append(line) }
        if lines.count > most {
            whole = false
            lines = Array(lines.prefix(most))
            var end = lines[most - 1]
            while end.count > 1, measure(end + "…") > width { end.removeLast() }
            lines[most - 1] = end + "…"
        }
        return (lines.joined(separator: "\n"), whole)
    }
}

extension LabelLayout {
    /// Text that must fit a mark, in as many lines as the mark has room for, with a margin to its edges.
    public static func broken(_ label: Layer.Label, unit: PlanPoint, margin: Double = 5, measure: (String, TextRole) -> (width: Double, height: Double)) -> Layer.Label {
        guard let fit = label.fit, label.anchor == .center else { return label }
        let size = measure(label.text, label.role), room = fit.x * unit.x - 2 * margin
        guard size.width > room else { return label }
        let most = Int((fit.y * unit.y - margin) / size.height)
        guard most >= 2 else { return label }
        let (text, whole) = TextLines.broken(label.text, width: room, most: most, splitsWords: false) { measure($0, label.role).width }
        guard whole, text.split(separator: "\n").allSatisfy({ measure(String($0), label.role).width <= room }) else { return label }
        var label = label
        label.text = text
        return label
    }
}

extension Panel {
    /// The hole of a ring when a request does not say one. The refined ring is slimmer, so its lengths are easier to compare.
    private static let contractHole = 0.35

    fileprivate var firstCoordinate: Double? { coordinates.min() }

    /// All bars, when nothing but rules stands beside them. Other marks, such as targets, need the axis.
    fileprivate var barsAlone: (bars: [Layer.Bar], horizontal: Bool)? {
        var all: [Layer.Bar] = [], directions: Set<Bool> = []
        for layer in layers {
            switch layer {
            case .bars(let bars, let horizontal): all += bars; directions.insert(horizontal)
            case .rules: continue
            default: return nil
            }
        }
        guard directions.count == 1, let horizontal = directions.first, !all.isEmpty else { return nil }
        return (all, horizontal)
    }

    /// All dots, when only rules stand beside them.
    fileprivate var dotsAlone: [Layer.Point]? {
        var all: [Layer.Point] = []
        for layer in layers {
            switch layer {
            case .points(let points): all += points
            case .rules: continue
            default: return nil
            }
        }
        let places = all.map { point -> PlanValue in if case .category = point.x { point.x } else { point.y } }
        return !all.isEmpty && Dictionary(grouping: places, by: { $0 }).values.allSatisfy { $0.count <= 2 } ? all : nil
    }

    /// The colours of pale bars that stand in front of wider ones.
    fileprivate var frontBars: [ColorRole] {
        guard let (bars, _) = barsAlone, bars.allSatisfy({ $0.paint.opacity < 1 && $0.dodge == nil }) else { return [] }
        let ratios = bars.compactMap { if case .ratio(let r) = $0.width { r } else { nil } }
        guard ratios.count == bars.count, let widest = ratios.max(), let narrowest = ratios.min(), narrowest < widest else { return [] }
        return Array(Set(bars.filter { $0.width == .ratio(narrowest) }.map(\.paint.role)))
    }

    fileprivate mutating func refineDots() {
        guard dotsAlone != nil else { return }
        layers = layers.map { layer in
            switch layer {
            case .points(let points): .points(points.map { var p = $0; (p.radius, p.outlined) = (ChartPlan.dotRadius, true); return p })
            // Stems and the lines between two dots, not the baseline.
            case .rules(let rules): .rules(rules.map { rule in
                guard rule.from != nil, rule.to != nil, case .category = rule.at, rule.stroke.width == nil else { return rule }
                var rule = rule
                rule.stroke.width = 2
                return rule
            })
            default: layer
            }
        }
    }

    /// A number that is higher than its floating column stands above it. `height` still includes the names below the plot.
    fileprivate mutating func liftLabels(height: Double, measure: ChartPlan.Measure) {
        guard case .number(let low, let high) = y.scale, high > low else { return }
        let bars = layers.flatMap { if case .bars(let bars, false) = $0 { bars } else { [Layer.Bar]() } }
        layers = layers.map { layer in
            guard case .labels(let labels) = layer else { return layer }
            return .labels(labels.map { label in
                let line = measure(label.text, label.role).height
                guard label.anchor == .center, label.fit == nil, case .category(let name) = label.x, let bar = bars.first(where: { $0.category == name }),
                      abs(bar.end - bar.start) / (high - low) * (height - 3 * line) < line else { return label }
                var label = label
                (label.y, label.anchor, label.distance, label.paint) = (.number(max(bar.start, bar.end)), .above, 3, Paint(.label))
                return label
            })
        }
    }

    /// Numbers on marks have the same separators as numbers on axes. "18400 of 20000" has two of them.
    fileprivate mutating func groupLabels(_ format: ChartNumberFormat) {
        layers = layers.map { layer in
            guard case .labels(let labels) = layer else { return layer }
            return .labels(labels.map { label in
                var label = label
                label.text = label.text.split(separator: " ", omittingEmptySubsequences: false).map { format.grouped(String($0)) }.joined(separator: " ")
                return label
            })
        }
    }

    fileprivate mutating func refineFrontBars() {
        let front = Set(frontBars)
        guard !front.isEmpty else { return }
        layers = layers.map { layer in
            guard case .bars(let bars, let horizontal) = layer else { return layer }
            return .bars(bars.map { var bar = $0; if front.contains(bar.paint.role) { bar.paint.opacity = 1 }; return bar }, horizontal: horizontal)
        }
    }

    var coordinates: [Double] {
        layers.flatMap { layer -> [Double] in
            switch layer {
            case .lines(let lines): lines.flatMap { $0.points.map(\.x) }
            case .areas(let areas): areas.flatMap { $0.samples.map(\.x) }
            default: []
            }
        }
    }

    /// An axis under lines or areas ends with the data. Whole numbers up to a dozen, such as months, all get a tick.
    fileprivate mutating func trimAxis(_ format: ChartNumberFormat, among peers: [Panel]) {
        let coordinates = peers.flatMap(\.coordinates)
        let own = layers.allSatisfy { layer in
            switch layer {
            case .lines, .areas, .points, .rules, .labels, .shapes: true
            default: false
            }
        }
        guard own, !equalUnits, x.isQuantitative, case .number(let a, let b) = x.scale, let low = coordinates.min(), let high = coordinates.max(),
              low < high, low >= a, high <= b, x.ticks.allSatisfy({ format.exact($0.value) == $0.label }) else { return }
        // Points without a line may lie further out.
        for case .points(let points) in peers.flatMap(\.layers) {
            guard points.allSatisfy({ if case .number(let v) = $0.x { v >= low && v <= high } else { false } }) else { return }
        }
        x.scale = .number(lower: low, upper: high)
        let whole = coordinates.allSatisfy { $0 == $0.rounded() }
        if whole, high - low <= 12 {
            x.ticks = stride(from: low, through: high, by: 1).map { Tick($0, format.exact($0)) }
        } else {
            x.ticks = Ticks.nice(low, high, format: format, extend: false).ticks
        }
    }

    /// Rules across the whole plot stop with the data, before the names at its side.
    fileprivate mutating func endRules(_ low: Double, _ high: Double) {
        layers = layers.map { layer in
            guard case .rules(let rules) = layer else { return layer }
            return .rules(rules.map { rule in
                guard rule.direction == .horizontal, rule.from == nil, rule.to == nil else { return rule }
                var rule = rule
                (rule.from, rule.to) = (low, high)
                return rule
            })
        }
    }

    /// A white line inside a bar cannot be seen on the bar's edge, where half of it lies on the background. There it takes the label colour.
    fileprivate mutating func showLinesOnEdges() {
        var edges: [String: Set<Double>] = [:]
        for case .bars(let bars, horizontal: false) in layers { for bar in bars { edges[bar.category, default: []].formUnion([bar.start, bar.end]) } }
        layers = layers.map { layer in
            guard case .cells(var cells) = layer else { return layer }
            for i in cells.indices {
                guard case .contrast = cells[i].paint.role, case .points = cells[i].height, case .category(let name) = cells[i].x, case .number(let y) = cells[i].y,
                      edges[name]?.contains(y) == true else { continue }
                cells[i].paint = Paint(.label)
            }
            return .cells(cells)
        }
    }

    /// Lines get stronger and lose the dots on their points; the last one stays. Dots without a line stay too.
    fileprivate mutating func refineMarks(plainLines: Bool, keepsDots: Bool, endsAll: Bool) {
        func isData(_ role: ColorRole) -> Bool { role.isMember || role == .area }
        var drawn: [ColorRole: Set<PlanPoint>] = [:], last: [ColorRole: PlanPoint] = [:], gaps: [ColorRole: Set<PlanPoint>] = [:]
        // Lines that stand beside each other have an end each.
        var ownEnds: Set<PlanPoint> = []
        for case .lines(let lines) in layers {
            for line in lines where isData(line.paint.role) {
                drawn[line.paint.role, default: []].formUnion(line.points)
                gaps[line.paint.role, default: []].formUnion(line.points.besideGaps)
                if endsAll, let end = line.points.last { ownEnds.insert(end) }
                if let end = line.points.last, end.x >= last[line.paint.role]?.x ?? -.infinity { last[line.paint.role] = end }
            }
        }
        let free = layers.flatMap { layer -> [Layer.Point] in if case .points(let points) = layer { points } else { [] } }
        // Later marks cover earlier ones. Where they share their place, the lower one gets larger and shows as a ring.
        let top = Dictionary(free.enumerated().map { ([$1.x, $1.y], $0) }, uniquingKeysWith: max)
        var position = 0
        layers = layers.compactMap { layer in
            switch layer {
            case .lines(let lines):
                return .lines(lines.map { line in
                    guard isData(line.paint.role) else { return line }
                    var line = line
                    if line.stroke.width == nil { line.stroke.width = 2.25 }
                    if plainLines { line.stroke.dash = [] }
                    return line
                })
            case .shapes(let shapes) where plainLines:
                return .shapes(shapes.map { shape in
                    guard let line = shape.line, isData(line.role) else { return shape }
                    var shape = shape
                    shape.stroke.dash = []
                    return shape
                })
            case .points(let points) where !drawn.isEmpty:
                let kept = points.compactMap { point -> Layer.Point? in
                    guard case .number(let x) = point.x, case .number(let y) = point.y, drawn[point.paint.role]?.contains(PlanPoint(x, y)) == true else { return point }
                    let place = PlanPoint(x, y), ends = keepsDots || ownEnds.contains(place) || last[point.paint.role] == place
                    // A line runs straight over missing values. Dots on both sides show where it does.
                    guard ends || gaps[point.paint.role]?.contains(place) == true else { return nil }
                    var point = point
                    (point.radius, point.outlined) = (ends ? 4 : 3, true)
                    if plainLines { point.symbol = .circle }
                    return point
                }
                return kept.isEmpty ? nil : .points(kept)
            case .points(let points) where drawn.isEmpty && free.allSatisfy({ $0.radius == 3.5 }):
                // Many observations need smaller dots, few can have larger ones. The edge keeps neighbours apart.
                let radius = free.count <= 40 ? 4.5 : free.count <= 150 ? 3.75 : 3
                return .points(points.map { point in
                    defer { position += 1 }
                    var point = point
                    let covered = top[[point.x, point.y]].map { $0 > position && free[$0].paint != point.paint } ?? false
                    (point.radius, point.outlined) = (covered ? radius * 1.7 : radius, true)
                    return point
                })
            case .sectors(let sectors) where sectors.allSatisfy({ $0.inner == Self.contractHole && $0.outer == sectors[0].outer }):
                return .sectors(sectors.map { var s = $0; s.inner = 0.6 * s.outer; return s })
            default: return layer
            }
        }
    }
}

extension AxisLabelLayout {
    /// Every n-th name of a long row of whole numbers, such as hours or days, keeps its label. Other names all stay.
    public static func thinned(_ axis: Axis, widths: [Double], plotWidth: Double) -> AxisLabelLayout? {
        guard case .category(let names) = axis.scale, names.count > 8, let widest = widths.max(), names.allSatisfy({ Int($0) != nil }) else { return nil }
        let step = max(1, Int(((widest + 14) * Double(names.count) / max(1, plotWidth)).rounded(.up)))
        return step == 1 ? .horizontal : .thinned(step)
    }
}

/// Moves texts of one height apart as little as possible.
public enum LabelSpread {
    /// `centers` are the wished places. The result has the same order, `height` between neighbours, and lies within
    /// `low...high`; `nil` when there is not enough room.
    public static func places(_ centers: [Double], height: Double, low: Double, high: Double) -> [Double]? {
        guard Double(centers.count) * height <= high - low + 1e-9 else { return nil }
        let order = centers.indices.sorted { (centers[$0], $0) < (centers[$1], $1) }
        // Texts that would touch form a block around the mean of their wishes.
        var blocks: [(sum: Double, count: Int)] = []
        func top(_ block: (sum: Double, count: Int)) -> Double {
            let length = Double(block.count) * height
            return min(max(block.sum / Double(block.count) - length / 2, low), high - length)
        }
        for i in order {
            blocks.append((centers[i], 1))
            while blocks.count > 1, top(blocks[blocks.count - 2]) + Double(blocks[blocks.count - 2].count) * height > top(blocks[blocks.count - 1]) + 1e-9 {
                let last = blocks.removeLast()
                blocks[blocks.count - 1].sum += last.sum
                blocks[blocks.count - 1].count += last.count
            }
        }
        var out = [Double](repeating: 0, count: centers.count), next = 0
        for block in blocks {
            for k in 0..<block.count { out[order[next]] = top(block) + (Double(k) + 0.5) * height; next += 1 }
        }
        return out
    }
}
