// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import Charts
import SwiftUI

/// One plot: Swift Charts draws marks and axes, SwiftUI paths draw everything without a native mark.
struct PanelView: View {
    let scene: ChartScene
    let index: Int
    let keys: Bool
    @Binding var selection: ChartItem.ID?
    let interactive: Bool

    private var panel: Panel { scene.plan.panels[index] }
    private var appearance: ChartAppearance { scene.appearance }

    /// Rings share one angle scale per chart, so every ring becomes its own chart.
    private var rings: [[Layer.Sector]] {
        panel.layers.compactMap { if case .sectors(let sectors) = $0 { sectors } else { nil } }
    }

    var body: some View {
        VStack(spacing: 4) {
            if let title = panel.title { appearance.text(title, .chartTitle, scene.color(.label)).lineLimit(1) }
            if rings.isEmpty {
                GeometryReader { geometry in
                    fitted(chart(width: Double(geometry.size.width)))
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
            } else {
                ZStack {
                    ForEach(Array(rings.enumerated()), id: \.offset) { _, ring in RingChart(scene: scene, ring: ring) }
                    GeometryReader { geometry in
                        overlay(plot: CGRect(origin: .zero, size: geometry.size), size: geometry.size, layers: overlayLayers.above, front: true)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
            }
        }
    }

    // MARK: Native chart

    private var ratio: CGFloat? {
        guard panel.equalUnits, case .number(let a, let b) = panel.x.scale, case .number(let c, let d) = panel.y.scale else { return nil }
        return (b - a) / (d - c)
    }

    /// Without axes the chart is its plot, so the frame itself carries the aspect ratio.
    @ViewBuilder private func fitted(_ content: some View) -> some View {
        if let ratio, panel.x.hidden, panel.y.hidden { content.aspectRatio(ratio, contentMode: .fit) } else { content }
    }

    private func chart(width: Double) -> some View {
        let layers = overlayLayers
        let labelLayout = xLabels(width)
        return Chart {
            ForEach(Array(native.enumerated()), id: \.offset) { _, layer in
                MarkLayer(scene: scene, layer: layer)
            }
            if native.isEmpty { anchor }
        }
        .modifier(PlotScales(x: panel.x.scale, y: panel.y.scale))
        .chartXAxis { xAxis(labelLayout) }
        .chartYAxis { yAxis(width) }
        .chartXAxis(panel.x.hidden ? .hidden : .automatic)
        .chartYAxis(panel.y.hidden ? .hidden : .automatic)
        .chartXAxisLabel(position: .bottom, alignment: .center) { axisTitle(panel.x) }
        .chartYAxisLabel(position: .top, alignment: .leading) { axisTitle(panel.y) }
        .chartLegend(.hidden)
        .chartPlotStyle { plot in
            if let ratio, !(panel.x.hidden && panel.y.hidden) { plot.aspectRatio(ratio, contentMode: .fit) } else { plot }
        }
        .chartBackground { proxy in
            measured(proxy) { plot, size in overlay(plot: plot, size: size, layers: layers.below, front: false) }
        }
        .chartOverlay { proxy in
            measured(proxy) { plot, size in
                let _ = record(proxy, plot, labelLayout)
                overlay(plot: plot, size: size, layers: layers.above, front: true)
            }
        }
    }

    private func measured<Content: View>(_ proxy: ChartProxy, @ViewBuilder content: @escaping (CGRect, CGSize) -> Content) -> some View {
        GeometryReader { geometry in
            if let anchor = proxy.plotFrame { content(geometry[anchor], geometry.size) }
        }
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

    private func axisTitle(_ axis: ChartGraphicsCore.Axis) -> some View {
        Group {
            if !axis.title.isEmpty, !axis.hidden { appearance.text(axis.title, axis.role, scene.color(.label)) }
        }
    }

    private func xLabels(_ width: Double) -> AxisLabelLayout {
        let face = appearance.face(panel.x.role)
        let texts: [String] = if case .category(let names) = panel.x.scale { names } else { panel.x.ticks.map(\.label) }
        return .choose(panel.x, widths: texts.map { face.size($0).width }, plotWidth: max(1, width - yLabelWidth(width) - 8))
    }

    private func yLabelWidth(_ width: Double) -> Double {
        guard !panel.y.hidden else { return 0 }
        let face = appearance.face(panel.y.role)
        let texts: [String] = if case .category(let names) = panel.y.scale { names } else { panel.y.ticks.map(\.label) }
        return min(width * 0.35, (texts.map { face.size($0).width }.max() ?? 0) + 1)
    }

    private func label(_ text: String, _ axis: ChartGraphicsCore.Axis) -> some View {
        appearance.text(text, axis.role, scene.color(.label))
    }

    @AxisContentBuilder private func xAxis(_ layout: AxisLabelLayout) -> some AxisContent {
        let vertical = layout == .vertical
        switch panel.x.scale {
        case .category(let names):
            AxisMarks(values: names) { mark in
                AxisValueLabel(collisionResolution: .disabled, orientation: vertical ? .vertical : .horizontal) {
                    if let name = mark.as(String.self) { label(name, panel.x) }
                }
            }
        case .number:
            AxisMarks(values: panel.x.ticks.map(\.value)) { mark in
                if panel.x.grid { AxisGridLine(stroke: scene.style(.hairline)).foregroundStyle(scene.color(.stroke)) }
                if let i = tick(mark, panel.x), shows(i, layout) {
                    AxisValueLabel(anchor: vertical ? nil : .top, collisionResolution: .disabled, orientation: vertical ? .vertical : .horizontal) {
                        label(panel.x.ticks[i].label, panel.x)
                    }
                }
            }
        }
    }

    @AxisContentBuilder private func yAxis(_ width: Double) -> some AxisContent {
        let limit = yLabelWidth(width)
        switch panel.y.scale {
        case .category(let names):
            AxisMarks(position: .leading, values: names) { mark in
                AxisValueLabel(collisionResolution: .disabled) {
                    if let name = mark.as(String.self) { wrapped(name, limit) }
                }
            }
        case .number:
            AxisMarks(position: .leading, values: panel.y.ticks.map(\.value)) { mark in
                if panel.y.grid { AxisGridLine(stroke: scene.style(.hairline)).foregroundStyle(scene.color(.stroke)) }
                if let i = tick(mark, panel.y) {
                    AxisValueLabel(anchor: .trailing, collisionResolution: .disabled) { wrapped(panel.y.ticks[i].label, limit) }
                }
            }
        }
    }

    private func wrapped(_ text: String, _ limit: Double) -> some View {
        label(text, panel.y).multilineTextAlignment(.trailing).lineLimit(2).frame(width: limit, alignment: .trailing)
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

    private func record(_ proxy: ChartProxy, _ plot: CGRect, _ layout: AxisLabelLayout) {
        let t = transform(plot)
        var worst = 0.0
        func compare(_ own: Double?, _ chart: CGFloat?) {
            guard let own else { return }
            worst = max(worst, chart.map { abs(Double($0) - own) } ?? .infinity)
        }
        switch panel.x.scale {
        case .number(let a, let b): for v in [a, (a + b) / 2, b] { compare(t.x(.number(v)).map { $0 - t.frame.x }, proxy.position(forX: v)) }
        case .category(let names): for n in names { compare(t.x(.category(n)).map { $0 - t.frame.x }, proxy.position(forX: n)) }
        }
        switch panel.y.scale {
        case .number(let a, let b): for v in [a, (a + b) / 2, b] { compare(t.y(.number(v)).map { $0 - t.frame.y }, proxy.position(forY: v)) }
        case .category(let names): for n in names { compare(t.y(.category(n)).map { $0 - t.frame.y }, proxy.position(forY: n)) }
        }
        let omitted = scene.log.panels[index]?.omittedLabels ?? []
        scene.log.panels[index] = .init(plotFrame: t.frame, deviation: worst, omittedLabels: omitted, axisLabels: layout)
    }

    private func overlay(plot: CGRect, size: CGSize, layers: [Layer], front: Bool) -> some View {
        let t = transform(plot)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(layers.enumerated()), id: \.offset) { _, layer in OverlayLayer(scene: scene, layer: layer, transform: t) }
            if front {
                if keys { KeyLetters(scene: scene, panel: panel, transform: t) }
                texts(t, size)
                if interactive { selectionLayer(t) }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(front && interactive)
    }

    private func texts(_ t: PlotTransform, _ size: CGSize) -> some View {
        let labels = panel.layers.flatMap { layer -> [Layer.Label] in if case .labels(let labels) = layer { labels } else { [] } }
        // Direct labels must not run into tick labels, so they stay within the plot when there are axes.
        let whole = PlanRect(x: 0, y: 0, width: Double(size.width), height: Double(size.height))
        let bounds = panel.x.hidden && panel.y.hidden ? whole : t.frame.grown(2)
        let result = LabelLayout.place(labels, in: t, bounds: bounds) { appearance.face($0.role).size($0.text) }
        if !labels.isEmpty {
            let old = scene.log.panels[index]
            scene.log.panels[index] = .init(plotFrame: t.frame, deviation: old?.deviation ?? 0, omittedLabels: result.omitted.map(\.text), axisLabels: old?.axisLabels ?? .horizontal)
        }
        return ForEach(Array(result.placed.enumerated()), id: \.offset) { _, item in
            appearance.text(item.label.text, item.label.role, scene.color(item.label.paint))
                .fixedSize()
                .background(item.label.backed ? scene.color(.background) : .clear)
                .position(x: item.frame.x + item.frame.width / 2, y: item.frame.y + item.frame.height / 2)
        }
    }

    // MARK: Selection

    private var items: [ChartItem] { scene.plan.items.filter { $0.panel == index } }

    @ViewBuilder private func selectionLayer(_ t: PlotTransform) -> some View {
        Color.clear.contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in
                selection = t.nearest(items, to: PlanPoint(Double(tap.location.x), Double(tap.location.y)))?.id
            })
        if let item = items.first(where: { $0.id == selection }), let p = t.point(item.x, item.y) {
            ZStack {
                Circle().stroke(scene.color(.background), lineWidth: 5)
                Circle().stroke(scene.color(.label), lineWidth: 2)
            }
            .frame(width: 18, height: 18).position(x: p.x, y: p.y).allowsHitTesting(false)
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

/// Swift Charts sectors fill one full turn clockwise from the top.
private struct RingChart: View {
    let scene: ChartScene
    let ring: [Layer.Sector]

    var body: some View {
        Chart(ring, id: \.id) { sector in
            SectorMark(angle: .value("Share", sector.end - sector.start), innerRadius: .ratio(sector.inner), outerRadius: .ratio(sector.outer), angularInset: ring.count > 1 ? 0.75 : 0)
                .foregroundStyle(scene.color(sector.paint))
        }
        .chartLegend(.hidden)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
    }
}
