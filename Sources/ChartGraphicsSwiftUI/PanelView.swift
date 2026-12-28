// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import Charts
import SwiftUI

/// One plot: Swift Charts draws marks and axes, SwiftUI paths draw everything without a native mark.
struct PanelView: View {
    let scene: ChartScene
    let index: Int
    let finished: FinishedPanel
    let keys: Bool
    @Binding var selection: ChartItem.ID?
    @Binding var viewport: ChartViewport
    let interactive: Bool
    let zoomable: Bool
    /// What the running gestures have already done. Two fingers may zoom and move at the same time.
    @State private var magnification = 1.0
    @State private var translation = CGSize.zero

    private var panel: Panel { finished.panel.visible(viewport, format: scene.plan.numberFormat) }
    private var appearance: ChartAppearance { scene.appearance }
    private var refines: Bool { scene.options.finish.refinesMarks }

    /// Rings share one angle scale per chart, so every ring becomes its own chart.
    private var rings: [[Layer.Sector]] {
        panel.layers.compactMap { if case .sectors(let sectors) = $0 { sectors } else { nil } }
    }

    var body: some View {
        VStack(spacing: 4) {
            if let title = panel.title { appearance.text(title, .chartTitle, scene.color(.label)).lineLimit(1) }
            if let caption = finished.caption {
                appearance.text(caption, .axisLabel, scene.color(refines ? .muted : .label)).frame(maxWidth: .infinity, alignment: .leading)
            }
            if rings.isEmpty {
                GeometryReader { geometry in
                    chart(geometry.size)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
                if let footnote = finished.footnote {
                    appearance.text(footnote, .axisLabel, scene.color(.muted)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ZStack {
                    ForEach(Array(rings.enumerated()), id: \.offset) { _, ring in ringChart(ring) }
                    GeometryReader { geometry in
                        let plot = CGRect(origin: .zero, size: geometry.size), page = geometry.frame(in: .global)
                        let _ = scene.log.panels[index] = .init(plotFrame: PlanRect(plot), pageFrame: PlanRect(page), deviation: 0, omittedLabels: [], axisLabels: .horizontal)
                        overlay(plot: plot, page: page, layers: overlayLayers.above, front: true)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
            }
        }
    }

    @ViewBuilder private func ringChart(_ ring: [Layer.Sector]) -> some View {
        if viewport.isWhole {
            RingChart(scene: scene, ring: ring)
        } else {
            // Sectors have no axes that could be cut, so the chart itself becomes larger.
            GeometryReader { geometry in
                let size = geometry.size, scale = viewport.scale, window = viewport.window
                RingChart(scene: scene, ring: ring)
                    .frame(width: size.width * scale, height: size.height * scale)
                    .offset(x: -window.x * size.width * scale, y: -window.y * size.height * scale)
            }
            .clipped()
        }
    }

    // MARK: Native chart

    private var ratio: CGFloat? {
        guard panel.equalUnits, case .number(let a, let b) = panel.x.scale, case .number(let c, let d) = panel.y.scale else { return nil }
        return (b - a) / (d - c)
    }

    private func chart(_ size: CGSize) -> some View {
        let width = Double(size.width)
        let layers = overlayLayers
        let insets = insets(width)
        let labelLayout = xLabels(width - insets.leading - insets.trailing)
        // The plot is a little smaller than this. Only the limits for small marks depend on it.
        let unit = PlotTransform(panel: panel, frame: PlanRect(x: 0, y: 0, width: max(1, width - Double(insets.leading + insets.trailing)),
                                                               height: max(1, Double(size.height - insets.top - insets.bottom)))).unit
        return Chart {
            ForEach(Array(native.enumerated()), id: \.offset) { _, layer in
                MarkLayer(scene: scene, layer: layer, unit: unit, categories: categories)
            }
            if native.isEmpty { anchor }
        }
        .modifier(PlotScales(x: panel.x.scale, y: panel.y.scale))
        .chartXAxis { xAxis(labelLayout) }
        .chartYAxis { yAxis(width) }
        .chartXAxis(panel.x.hidden ? .hidden : .automatic)
        .chartYAxis(panel.y.hidden ? .hidden : .automatic)
        .modifier(AxisTitles(x: axisTitle(panel.x), y: axisTitle(panel.y), trailing: panel.trailing.flatMap(axisTitle), available: size.width - insets.leading - insets.trailing))
        .chartLegend(.hidden)
        .chartPlotStyle { plot in
            // Swift Charts draws marks beyond the ends of the axes. That is wanted at the edge of a whole plot only.
            if let ratio { plot.aspectRatio(ratio, contentMode: .fit).modifier(Clipped(enabled: !viewport.isWhole)) } else { plot.modifier(Clipped(enabled: !viewport.isWhole)) }
        }
        .chartBackground { proxy in
            measured(proxy) { plot, page, _ in overlay(plot: plot, page: page, layers: layers.below, front: false) }
        }
        .chartOverlay { proxy in
            measured(proxy) { plot, page, origin in
                let _ = record(proxy, plot, origin, page, labelLayout, shortened(width, height: plot.height) + finished.cutNames)
                overlay(plot: plot, page: page, layers: layers.above, front: true, available: size)
            }
        }
        .padding(insets)
    }

    private func measured<Content: View>(_ proxy: ChartProxy, @ViewBuilder content: @escaping (CGRect, CGRect, CGPoint) -> Content) -> some View {
        GeometryReader { geometry in
            if let anchor = proxy.plotFrame { content(plotRect(proxy, geometry[anchor]), geometry.frame(in: .global), geometry[anchor].origin) }
        }
    }

    /// The rectangle that the scales of the chart really span. The anchor has the exact origin, but a size rounded to whole points.
    private func plotRect(_ proxy: ChartProxy, _ anchor: CGRect) -> CGRect {
        func span(_ scale: ChartGraphicsCore.Axis.Scale, number: (Double) -> CGFloat?, name: (String) -> CGFloat?, _ size: CGFloat) -> (CGFloat, CGFloat) {
            switch scale {
            case .number(let a, let b):
                guard let p = number(a), let q = number(b) else { return (0, size) }
                return (min(p, q), abs(q - p))
            case .category(let names):
                guard let first = names.first.flatMap(name), let last = names.last.flatMap(name) else { return (0, size) }
                // Positions are the middles of equal bands.
                let band = names.count > 1 ? (last - first) / CGFloat(names.count - 1) : 2 * first
                return (first - band / 2, band * CGFloat(names.count))
            }
        }
        let (x, width) = span(panel.x.scale, number: { proxy.position(forX: $0) }, name: { proxy.position(forX: $0) }, anchor.width)
        let (y, height) = span(panel.y.scale, number: { proxy.position(forY: $0) }, name: { proxy.position(forY: $0) }, anchor.height)
        return CGRect(x: anchor.minX + x, y: anchor.minY + y, width: width, height: height)
    }

    /// Charts without a native mark still need one for their scales. It has no colour and no meaning.
    @ChartContentBuilder private var anchor: some ChartContent {
        let x = Self.first(panel.x.scale), y = Self.first(panel.y.scale)
        MarkLayer(scene: scene, layer: .points([Layer.Point(id: "anchor", x: x, y: y, radius: 0.5, paint: Paint(.background, opacity: 0))]))
    }

    private static func first(_ scale: ChartGraphicsCore.Axis.Scale) -> PlanValue {
        switch scale {
        case .number(let a, _): .number(a)
        case .category(let names): .category(names.first ?? "")
        }
    }

    private var categories: [String] { if case .category(let names) = panel.x.scale { names } else { [] } }

    private var native: [Layer] { panel.layers.filter { !$0.isOverlay } }

    /// Shapes go behind the marks unless they follow bars, areas or lines. Text always stays in front.
    private var overlayLayers: (below: [Layer], above: [Layer]) {
        var below: [Layer] = [], above: [Layer] = []
        var covered = false
        for layer in panel.layers {
            switch layer {
            case .labels: above.append(layer)
            case .shapes, .arrows, .images: if covered { above.append(layer) } else { below.append(layer) }
            case .points: break
            default: covered = true
            }
        }
        return (below, above)
    }

    // MARK: Axes
    // Swift Charts picks the defaults of `AxisMarks` and `AxisValueLabel` by the SDK version that the program was linked with.
    // Every option that moves a label or a mark is therefore written out, so an app, a command and a test draw the same picture.

    private func axisTitle(_ axis: ChartGraphicsCore.Axis) -> AnyView? {
        axis.title.isEmpty || axis.hidden ? nil : AnyView(appearance.text(axis.title, axis.role, scene.color(refines ? .muted : .label)))
    }

    private func xLabels(_ width: Double) -> AxisLabelLayout {
        let face = appearance.face(panel.x.role)
        let texts: [String] = if case .category(let names) = panel.x.scale { names } else { panel.x.ticks.map(\.label) }
        let widths = texts.map { face.size($0).width }, plotWidth = max(1, width - yLabelWidth(width) - Self.labelGap - trailingWidth)
        if case .number = panel.x.scale, !finished.lines.isEmpty { return .horizontal }
        if refines, let thinned = AxisLabelLayout.thinned(panel.x, widths: widths, plotWidth: plotWidth) { return thinned }
        if !finished.lines.isEmpty { return .horizontal }
        return .choose(panel.x, widths: widths, plotWidth: plotWidth)
    }

    private func yLabelWidth(_ width: Double) -> Double {
        guard !panel.y.hidden else { return 0 }
        let face = appearance.face(panel.y.role)
        let texts: [String] = if case .category(let names) = panel.y.scale { names } else { panel.y.ticks.map(\.label) }
        return min(width * 0.35, (texts.map { face.size($0).width }.max() ?? 0) + 1)
    }

    private var trailingWidth: Double {
        guard let axis = panel.trailing else { return 0 }
        let face = appearance.face(axis.role)
        return (axis.ticks.map { face.size($0.label).width }.max() ?? 0) + Self.labelGap
    }

    /// Line breaks fall between words, so lines are only counted on for a good part of their length.
    private func shortened(_ width: Double, height: Double) -> [String] {
        guard !panel.y.hidden, case .category(let names) = panel.y.scale else { return [] }
        let limit = yLabelWidth(width), face = appearance.face(panel.y.role)
        return names.filter { face.size($0).width > limit * 0.8 * Double(nameLines(names.count, height: height)) }
    }

    /// Numbers that measure step back behind names.
    private func tickColor(_ axis: ChartGraphicsCore.Axis) -> SwiftUI.Color { scene.color(refines && (axis.isQuantitative || axis.isTime) ? .muted : .label) }

    private func label(_ text: String, _ axis: ChartGraphicsCore.Axis) -> some View {
        appearance.text(text, axis.role, tickColor(axis)).multilineTextAlignment(.center)
    }

    @AxisContentBuilder private func xAxis(_ layout: AxisLabelLayout) -> some AxisContent {
        let vertical = layout == .vertical
        switch panel.x.scale {
        case .category(let names):
            AxisMarks(preset: .aligned, position: .bottom, values: names) { mark in
                AxisValueLabel(centered: true, anchor: vertical ? nil : .top, collisionResolution: .disabled, offsetsMarks: false, orientation: vertical ? .vertical : .horizontal, verticalSpacing: refines ? Self.tickGap : nil) {
                    if let name = mark.as(String.self), shows(names.firstIndex(of: name) ?? 0, layout) { label(finished.lines[name] ?? name, panel.x) }
                }
            }
        case .number:
            AxisMarks(preset: .aligned, position: .bottom, values: panel.x.ticks.map(\.value)) { mark in
                if let i = tick(mark, panel.x), shows(i, layout) {
                    AxisValueLabel(centered: false, anchor: vertical ? nil : .top, collisionResolution: .disabled, offsetsMarks: false, orientation: vertical ? .vertical : .horizontal, verticalSpacing: refines ? Self.tickGap : nil) {
                        label(finished.lines[panel.x.ticks[i].label] ?? panel.x.ticks[i].label, panel.x)
                    }
                }
            }
        }
    }

    @AxisContentBuilder private func yAxis(_ width: Double) -> some AxisContent {
        let limit = yLabelWidth(width)
        switch panel.y.scale {
        case .category(let names):
            // The native label only keeps the room free. Its vertical place within a band depends on the linked SDK,
            // so `categoryNames` draws the names at the middle of the bands.
            AxisMarks(preset: .aligned, position: .leading, values: names) { _ in
                AxisValueLabel(centered: false, anchor: .trailing, collisionResolution: .disabled, offsetsMarks: false, horizontalSpacing: Self.labelGap) {
                    Color.clear.frame(width: limit, height: 1)
                }
            }
        case .number:
            AxisMarks(preset: .aligned, position: .leading, values: panel.y.ticks.map(\.value)) { mark in
                if let i = tick(mark, panel.y) {
                    AxisValueLabel(centered: false, anchor: .trailing, collisionResolution: .disabled, offsetsMarks: false, horizontalSpacing: Self.labelGap) { wrapped(panel.y.ticks[i].label, limit) }
                }
            }
            if let axis = panel.trailing {
                AxisMarks(preset: .aligned, position: .trailing, values: axis.ticks.map(\.value)) { mark in
                    if let i = tick(mark, axis) {
                        AxisValueLabel(centered: false, anchor: .leading, collisionResolution: .disabled, offsetsMarks: false, horizontalSpacing: Self.labelGap) {
                            label(axis.ticks[i].label, axis).fixedSize()
                        }
                    }
                }
            }
        }
    }

    /// Native grid lines would lie in front of shapes and arrows, so the grid is drawn behind them.
    private func grid(_ t: PlotTransform) -> some View {
        Path { path in
            for tick in panel.x.ticks where panel.x.grid && !panel.x.hidden {
                guard let x = t.x(.number(tick.value)) else { continue }
                path.move(to: CGPoint(x: x, y: t.frame.y))
                path.addLine(to: CGPoint(x: x, y: t.frame.maxY))
            }
            for tick in panel.y.ticks where panel.y.grid && !panel.y.hidden {
                guard let y = t.y(.number(tick.value)) else { continue }
                path.move(to: CGPoint(x: t.frame.x, y: y))
                path.addLine(to: CGPoint(x: finished.gridEnd.flatMap { t.x(.number($0)) }.map { min($0, t.frame.maxX) } ?? t.frame.maxX, y: y))
            }
        }
        .stroke(scene.color(.stroke), style: scene.style(.hairline))
    }

    @ViewBuilder private func categoryNames(_ t: PlotTransform) -> some View {
        if case .category(let names) = panel.y.scale, !panel.y.hidden {
            let limit = yLabelWidth(t.frame.maxX), line = appearance.face(panel.y.role).lineHeight
            // Below three quarters nobody could read it, so names touch from there on.
            let scale = refines ? min(1, max(0.75, t.frame.height / Double(max(1, names.count)) / line)) : 1
            ForEach(names, id: \.self) { name in
                if let y = t.y(.category(name)) {
                    wrapped(name, limit, scale: scale, most: nameLines(names.count, height: t.frame.height)).position(x: t.frame.x - Self.labelGap - limit / 2, y: y)
                }
            }
        }
    }

    /// Under the plot. The lowest number beside it and the first number below it would otherwise nearly touch.
    private static let tickGap = 7.0

    /// Between tick labels and the plot. Symbols on the edge of the plot need it.
    private static let labelGap = 6.0

    /// Room for labels that reach beyond the ends of the axes.
    private func insets(_ width: Double) -> EdgeInsets {
        var out = axisInsets(width)
        guard let room = finished.tableRoom else { return out }
        // The table goes on from the texts of the y axis, which already have their room.
        let beside = panel.y.hidden ? 0 : yLabelWidth(width) + Self.labelGap
        out.leading = max(out.leading, room.leading - beside)
        out.trailing = max(out.trailing, room.trailing)
        out.top += room.top
        out.bottom = max(out.bottom, room.bottom)
        return out
    }

    private func axisInsets(_ width: Double) -> EdgeInsets {
        let line = appearance.face(panel.y.role).lineHeight / 2
        var out = EdgeInsets()
        if case .number = panel.y.scale, !panel.y.hidden {
            if panel.x.hidden { out.bottom = line }
            if panel.y.title.isEmpty { out.top = line }
        }
        if case .number(let a, let b) = panel.x.scale, !panel.x.hidden, let first = panel.x.ticks.first, let last = panel.x.ticks.last {
            let beside = panel.y.hidden ? 0 : yLabelWidth(width) + Self.labelGap
            func half(_ tick: Tick) -> Double { scene.measure(finished.lines[tick.label] ?? tick.label, panel.x.role).width / 2 }
            out.leading = max(0, half(first) - (first.value - a) / (b - a) * (width - beside) - beside)
            out.trailing = max(0, half(last) - (b - last.value) / (b - a) * (width - beside))
        }
        return out
    }

    /// A name beside the plot takes as many lines as its row has room for, up to four.
    private func nameLines(_ rows: Int, height: Double) -> Int {
        guard refines else { return 2 }
        return min(4, max(2, Int((height / Double(max(1, rows)) - 2) / appearance.face(panel.y.role).lineHeight)))
    }

    private func wrapped(_ text: String, _ limit: Double, scale: Double = 1, most: Int = 2) -> some View {
        appearance.text(text, panel.y.role, tickColor(panel.y), scale: scale).multilineTextAlignment(.trailing).lineLimit(most).frame(width: limit, alignment: .trailing)
    }

    private func tick(_ mark: AxisValue, _ axis: ChartGraphicsCore.Axis) -> Int? {
        guard let value = mark.as(Double.self) else { return nil }
        return axis.ticks.indices.min { abs(axis.ticks[$0].value - value) < abs(axis.ticks[$1].value - value) }
    }

    private func shows(_ index: Int, _ layout: AxisLabelLayout) -> Bool {
        if case .thinned(let n) = layout { index % n == 0 } else { true }
    }

    // MARK: Overlay

    private func transform(_ plot: CGRect) -> PlotTransform {
        PlotTransform(panel: panel, frame: PlanRect(plot))
    }

    /// The ends of both scales define the plot. Every tick, category and item in between is compared with Swift Charts.
    private func record(_ proxy: ChartProxy, _ plot: CGRect, _ origin: CGPoint, _ page: CGRect, _ layout: AxisLabelLayout, _ shortened: [String]) {
        let t = transform(plot)
        var worst = 0.0
        func compare(_ own: Double?, _ chart: CGFloat?, _ start: CGFloat) {
            guard let own else { return }
            worst = max(worst, chart.map { abs(Double($0 + start) - own) } ?? .infinity)
        }
        func values(_ axis: ChartGraphicsCore.Axis, _ items: [PlanValue]) -> [PlanValue] {
            switch axis.scale {
            case .number(let a, let b): [.number(a), .number((a + b) / 2), .number(b)] + axis.ticks.map { .number($0.value) } + items
            case .category(let names): names.map { .category($0) } + items
            }
        }
        for value in values(panel.x, visibleItems(t).map(\.x)) {
            switch value {
            case .number(let v): compare(t.x(value), proxy.position(forX: v), origin.x)
            case .category(let name): compare(t.x(value), proxy.position(forX: name), origin.x)
            }
        }
        for value in values(panel.y, visibleItems(t).map(\.y)) {
            switch value {
            case .number(let v): compare(t.y(value), proxy.position(forY: v), origin.y)
            case .category(let name): compare(t.y(value), proxy.position(forY: name), origin.y)
            }
        }
        let omitted = scene.log.panels[index]?.omittedLabels ?? []
        scene.log.panels[index] = .init(plotFrame: t.frame, pageFrame: PlanRect(plot.offsetBy(dx: page.minX, dy: page.minY)), deviation: worst, omittedLabels: omitted, axisLabels: layout, shortenedNames: shortened)
        scene.log.drawn[index] = finished
    }

    private func overlay(plot: CGRect, page: CGRect, layers: [Layer], front: Bool, available: CGSize? = nil) -> some View {
        let t = transform(plot), size = page.size
        let table = finished.tableRoom.map { _ in TableLayout.drawing(finished, in: t, legend: tableLegend, measure: scene.measure) }
        return ZStack(alignment: .topLeading) {
            if !front {
                grid(t)
                if let table { DataTableView.rules(table, scene) }
            }
            if front, rings.isEmpty { categoryNames(t) }
            ZStack(alignment: .topLeading) {
                ForEach(Array(layers.enumerated()), id: \.offset) { _, layer in OverlayLayer(scene: scene, layer: layer, transform: t) }
                if front {
                    if panel.valueBreak != nil { BreakView(scene: scene, signs: BreakLayout.signs(panel, in: t)) }
                    let labels = directLabels(t, size, available ?? size)
                    if keys { KeyLetters(scene: scene, panel: panel, transform: t, taken: labels.map(\.frame)) }
                    texts(labels)
                    ends(t)
                    if finished.panel.valueLines != nil { ValueLineView(scene: scene, drawings: valueLines(t)) }
                    if finished.panel.changes != nil { ChangeView(scene: scene, drawings: changes(t)) }
                    if interactive { selectionRing(t) }
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .modifier(Clipped(enabled: !viewport.isWhole, to: plot))
            if front, let table { DataTableView(scene: scene, drawing: table, legend: tableLegend, keys: keys) }
            // Outside the clipped part, which is made anew when the zoom starts. That would end the gesture.
            if front, interactive { touch(t) }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(front && interactive)
    }

    private var tableLegend: [LegendEntry] { scene.plan.finishedLegend(scene.options.finish, keepsDashes: keys) }

    private func directLabels(_ t: PlotTransform, _ size: CGSize, _ available: CGSize) -> [LabelLayout.Placed] {
        let all = panel.layers.flatMap { layer -> [Layer.Label] in if case .labels(let labels) = layer { labels } else { [] } }
        // Text of the hidden part is not left out, it is elsewhere.
        var labels = viewport.isWhole ? all : all.filter { label in t.point(label.x, label.y).map { shows($0, t) } ?? true }
        if refines { labels = labels.map { LabelLayout.broken($0, unit: t.unit, measure: scene.measure) } }
        // Direct labels must not run into tick labels, so they stay within the plot when there are axes.
        // A plot with equal units may leave free space on both sides, which labels can use.
        let x = max(0, Double(available.width - size.width)), y = max(0, Double(available.height - size.height))
        let whole = PlanRect(x: -x / 2, y: -y / 2, width: Double(size.width) + x, height: Double(size.height) + y)
        let bounds = !viewport.isWhole ? t.frame : panel.x.hidden && panel.y.hidden ? whole : t.frame.grown(2)
        let result = LabelLayout.place(labels, in: t, bounds: bounds, lines: labels.isEmpty ? [] : LabelLayout.lines(of: panel, in: t)) {
            let size = scene.measure($0.text, $0.role), scale = $0.scale ?? 1
            return (size.width * scale, size.height * scale)
        }
        if !labels.isEmpty {
            scene.log.panels[index]?.omittedLabels = result.omitted.map(\.text)
        }
        return result.placed
    }

    private func texts(_ labels: [LabelLayout.Placed]) -> some View {
        ForEach(Array(labels.enumerated()), id: \.offset) { _, item in
            appearance.text(item.label.text, item.label.role, scene.color(item.label.paint), scale: item.label.scale ?? 1)
                .multilineTextAlignment(refines ? .center : .leading)
                .fixedSize()
                .background(item.label.backed ? scene.color(.background) : scene.plate(item.label.paint) ?? .clear)
                .position(x: item.frame.x + item.frame.width / 2, y: item.frame.y + item.frame.height / 2)
        }
    }

    private func changes(_ t: PlotTransform) -> [ChangeLayout.Drawing] { ChangeLayout.drawings(visible, in: t, measure: scene.measure) }
    private func valueLines(_ t: PlotTransform) -> [ValueLineLayout.Drawing] { ValueLineLayout.drawings(visible, in: t, measure: scene.measure) }
    /// The finished panel with the part that a zoom shows.
    private var visible: FinishedPanel {
        var visible = finished
        visible.panel = panel
        return visible
    }

    /// Values at bars stand still, names of series share the edge of the plot.
    @ViewBuilder private func ends(_ t: PlotTransform) -> some View {
        let gap = 6.0, radius = finished.markRadius
        ForEach(Array(finished.values.enumerated()), id: \.offset) { _, end in
            if let p = t.point(end.x, end.y), viewport.isWhole || shows(p, t) {
                let size = scene.measure(end.text, .axisLabel), w = size.width / 2 + gap, h = size.height / 2 + gap / 2
                let horizontal = end.side == .leading || end.side == .trailing, shift = end.shift * (horizontal ? t.unit.y : t.unit.x)
                appearance.text(end.text, .axisLabel, scene.endColor(end.role)).fixedSize()
                    .background(scene.plate(Paint(end.role)) ?? .clear)
                    .position(x: p.x + (end.side == .trailing ? w + radius : end.side == .leading ? -w - radius : shift),
                              y: p.y + (end.side == .below ? h + radius : end.side == .above ? -h - radius : horizontal ? shift : 0))
            }
        }
        if viewport.isWhole, !finished.names.isEmpty {
            let height = appearance.face(.legendLabel).lineHeight, points = finished.names.map { t.point($0.x, $0.y) ?? PlanPoint(0, 0) }
            let edge = points.map(\.x).max() ?? 0
            // Without room for all lines of text they stay at their wishes, because no name may disappear.
            let places = LabelSpread.places(points.map(\.y), height: height, low: t.frame.y - height / 2, high: t.frame.maxY + height / 2) ?? points.map(\.y)
            ForEach(Array(finished.names.enumerated()), id: \.offset) { i, end in
                appearance.text(end.text, .legendLabel, scene.nameColor(end.role)).fixedSize()
                    .position(x: edge + gap + 2 + scene.measure(end.text, .legendLabel).width / 2, y: places[i])
            }
        }
    }

    /// Items and labels in the visible part of the plot.
    private func shows(_ p: PlanPoint, _ t: PlotTransform) -> Bool {
        let f = t.frame.grown(0.01)
        return p.x >= f.x && p.x <= f.maxX && p.y >= f.y && p.y <= f.maxY
    }

    // MARK: Selection and zoom

    private var items: [ChartItem] { scene.plan.items.filter { $0.panel == index } }

    private func visibleItems(_ t: PlotTransform) -> [ChartItem] {
        viewport.isWhole ? items : items.filter { item in t.point(item.x, item.y).map { shows($0, t) } ?? false }
    }

    /// Two fingers zoom around the place between them.
    private func magnify(_ t: PlotTransform) -> some Gesture {
        MagnifyGesture().onChanged { value in
            let p = value.startLocation, f = t.frame
            viewport = viewport.zoomed(by: Double(value.magnification) / magnification, at: PlanPoint((Double(p.x) - f.x) / f.width, (Double(p.y) - f.y) / f.height))
            magnification = Double(value.magnification)
        }
        .onEnded { _ in magnification = 1 }
    }

    /// Moves the visible part. The whole plot does not move, so a page around the chart still scrolls.
    private func drag(_ t: PlotTransform) -> some Gesture {
        DragGesture(minimumDistance: 8).onChanged { value in
            let dx = value.translation.width - translation.width, dy = value.translation.height - translation.height
            viewport = viewport.moved(x: -Double(dx) / t.frame.width, y: -Double(dy) / t.frame.height)
            translation = value.translation
        }
        .onEnded { _ in translation = .zero }
    }

    private func touch(_ t: PlotTransform) -> some View {
        Color.clear.contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in
                selection = t.nearest(visibleItems(t), to: PlanPoint(Double(tap.location.x), Double(tap.location.y)))?.id
            })
            .simultaneousGesture(magnify(t), including: zoomable ? .all : .subviews)
            .simultaneousGesture(drag(t), including: zoomable && !viewport.isWhole ? .all : .subviews)
    }

    @ViewBuilder private func selectionRing(_ t: PlotTransform) -> some View {
        if let item = visibleItems(t).first(where: { $0.id == selection }), let p = t.point(item.x, item.y) {
            ZStack {
                Circle().stroke(scene.color(.background), lineWidth: 5)
                Circle().stroke(scene.color(.label), lineWidth: 2)
            }
            .frame(width: 18, height: 18).position(x: p.x, y: p.y).allowsHitTesting(false)
        }
    }
}

/// Cuts at the edge of the plot. A whole plot is not cut: symbols and lines on its edge stay complete.
private struct Clipped: ViewModifier {
    let enabled: Bool
    var to: CGRect?

    func body(content: Content) -> some View {
        if !enabled {
            content
        } else if let to {
            content.clipShape(Path(to))
        } else {
            content.clipped()
        }
    }
}

extension PlanRect {
    init(_ r: CGRect) { self.init(x: Double(r.minX), y: Double(r.minY), width: Double(r.width), height: Double(r.height)) }
}

private struct PlotScales: ViewModifier {
    let x: ChartGraphicsCore.Axis.Scale
    let y: ChartGraphicsCore.Axis.Scale

    func body(content: Content) -> some View {
        switch (x, y) {
        case (.number(let a, let b), .number(let c, let d)): content.chartXScale(domain: a...b).chartYScale(domain: c...d)
        case (.category(let n), .number(let c, let d)): content.chartXScale(domain: n).chartYScale(domain: c...d)
        case (.number(let a, let b), .category(let m)): content.chartXScale(domain: a...b).chartYScale(domain: m)
        case (.category(let n), .category(let m)): content.chartXScale(domain: n).chartYScale(domain: m)
        }
    }
}

private struct AxisTitles: ViewModifier {
    let x: AnyView?
    let y: AnyView?
    /// The title of a second scale, at the right end of the same line.
    var trailing: AnyView?
    /// The width that the chart was offered.
    let available: CGFloat

    private func line(_ y: AnyView) -> AnyView {
        guard let trailing else { return y }
        // Swift Charts offers a title only the width it asks for.
        return AnyView(HStack(alignment: .bottom, spacing: 16) { y; Spacer(minLength: 0); trailing.multilineTextAlignment(.trailing) }.frame(width: max(0, available)))
    }

    /// Even an empty title takes room from the plot, so there is none without text.
    /// Swift Charts draws two native titles in a random order. The upper one therefore only keeps its room,
    /// and its text is drawn after the chart at the same place. So the text of a PDF always has the same order.
    func body(content: Content) -> some View {
        switch (x, y.map(line)) {
        case (let x?, let y?):
            content.chartXAxisLabel(position: .bottom, alignment: .center) { x }.chartYAxisLabel(position: .top, alignment: .leading) { y.hidden() }
                .overlay {
                    // Equal units can make the chart narrower than its title. The chart is centred, so the title may go on to the edge.
                    GeometryReader { chart in y.frame(width: (available + chart.size.width) / 2, alignment: .leading) }.allowsHitTesting(false)
                }
        case (let x?, nil): content.chartXAxisLabel(position: .bottom, alignment: .center) { x }
        case (nil, let y?): content.chartYAxisLabel(position: .top, alignment: .leading) { y }
        case (nil, nil): content
        }
    }
}

/// Swift Charts sectors fill one full turn clockwise from the top.
private struct RingChart: View {
    let scene: ChartScene
    let ring: [Layer.Sector]

    var body: some View {
        Chart(ring, id: \.id) { sector in
            SectorMark(angle: .value("Share", sector.end - sector.start), innerRadius: .ratio(sector.inner / sector.outer), outerRadius: .ratio(sector.outer), angularInset: ring.count > 1 ? max(0.75, (scene.marks?.gap ?? 0) / 2) : 0)
                .foregroundStyle(scene.fill(sector.paint))
                .corners(scene.marks.map { $0.radius * 2 / 3 })
        }
        .chartLegend(.hidden)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
    }
}
