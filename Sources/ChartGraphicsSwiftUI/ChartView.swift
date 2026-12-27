// SPDX-License-Identifier: Apache-2.0
import Accessibility
import ChartGraphicsCore
import SwiftUI

/// Draws any plan with the resolved style. The host owns the selection; a static export passes none.
public struct ChartView: View {
    private let scene: ChartScene
    @Binding private var selection: ChartItem.ID?
    @Binding private var viewport: ChartViewport
    private let interactive: Bool
    private let zoomable: Bool
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor

    /// A static drawing, of the whole plots or of a part of them.
    public init(_ scene: ChartScene, viewport: ChartViewport = .whole) {
        self.scene = scene
        _selection = .constant(nil)
        _viewport = .constant(viewport)
        interactive = false
        zoomable = false
    }
    /// Selects the nearest item on tap, and steps through all items with the arrow keys.
    public init(_ scene: ChartScene, selection: Binding<ChartItem.ID?>) {
        self.scene = scene
        _selection = selection
        _viewport = .constant(.whole)
        interactive = true
        zoomable = false
    }
    /// Also zooms with two fingers or the keys + and -, moves the visible part by dragging, and shows everything again with 0.
    /// All panels share one viewport. Axes with categories stay complete.
    public init(_ scene: ChartScene, selection: Binding<ChartItem.ID?>, viewport: Binding<ChartViewport>) {
        self.scene = scene
        _selection = selection
        _viewport = viewport
        interactive = true
        zoomable = scene.plan.isZoomable
    }

    private var plan: ChartPlan { scene.plan }
    private var keys: Bool { scene.options.redundancyKeys ?? withoutColor }

    private var finish: ChartFinish { scene.options.finish }

    public var body: some View {
        // A finish depends on the size. The plain drawing does without the reader, whose rounding could move it.
        Group {
            if finish == .plain, plan.dataTable == nil, plan.othersNote == nil {
                content(legend: !plan.legend.isEmpty)
            } else {
                GeometryReader { geometry in
                    let showsTable = tableFits(geometry.size)
                    content(legend: showsTable || (!plan.legend.isEmpty && plan.namesAtEnds(finish, width: Double(geometry.size.width), measure: scene.measure).isEmpty), table: showsTable, width: Double(geometry.size.width))
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
        }
        .padding(12)
        .background(scene.color(.background))
        // Axes, bearings and civil time keep their direction in every language.
        .environment(\.layoutDirection, .leftToRight)
        .modifier(KeyboardSelection(items: plan.items, selection: $selection, enabled: interactive))
        .modifier(KeyboardZoom(viewport: $viewport, enabled: zoomable))
        .modifier(ChartAccessibility(plan: plan, selection: $selection, interactive: interactive, viewport: $viewport, zoomable: zoomable))
        // Keys and VoiceOver can select an item outside the visible part.
        .onChange(of: selection) { _, id in
            if zoomable, let item = plan.items.first(where: { $0.id == id }), let place = plan.place(of: item) { viewport = viewport.revealing(place) }
        }
    }

    /// The entries that the legend shows. A data table has the others.
    private func entries(table: Bool) -> [LegendEntry] {
        let all = plan.finishedLegend(finish, keepsDashes: keys)
        return table ? plan.legendBesideTable(all) : all
    }

    /// The entries behind the member that stands for several small ones, as many as three lines of this width hold.
    private func othersNote(width: Double) -> String? {
        plan.othersNote?.text(width: width) { scene.measure($0, .swatchCaption).width }
    }

    /// One answer for the legend and the plot. Without room the report names the size that has it.
    private func tableFits(_ size: CGSize) -> Bool {
        guard plan.dataTable != nil else { return false }
        var above = 0.0
        if let title = scene.options.title, !title.isEmpty {
            let own = scene.measure(title, .chartTitle)
            above += own.height * max(1, (own.width / Double(size.width) * 1.1).rounded(.up)) + 8
        }
        if !entries(table: true).isEmpty { above += max(14, scene.measure("0", .legendLabel).height) + 8 }
        if scene.options.showsNotes, !plan.notes.isEmpty {
            let own = scene.measure(plan.notes.joined(separator: " · "), .swatchCaption)
            above += own.height * max(1, (own.width / Double(size.width) * 1.1).rounded(.up)) + 8
        }
        if let note = othersNote(width: Double(size.width)) { above += scene.measure(note, .swatchCaption).height + 8 }
        guard let fit = plan.tableFit(finish, width: Double(size.width), height: Double(size.height) - above, measure: scene.measure) else { return false }
        scene.log.sizeForTable = fit.room == nil ? CGSize(width: fit.neededWidth + 24, height: fit.neededHeight + above + 24) : nil
        return fit.room != nil
    }

    private func content(legend: Bool, table: Bool = false, width: Double = 0) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title = scene.options.title, !title.isEmpty {
                scene.appearance.text(title, .chartTitle, scene.color(.label)).fixedSize(horizontal: false, vertical: true)
            }
            if legend, finish.refinesMarks, case let shares = plan.legendShares, !shares.isEmpty {
                // A ring or a waffle leaves half of the width free, and its shares are read together with the names.
                HStack(spacing: 28) {
                    panels(table: false).aspectRatio(1, contentMode: .fit)
                    ShareList(scene: scene, shares: shares, keys: keys)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                if legend, case let entries = entries(table: table), !entries.isEmpty { LegendView(scene: scene, entries: entries, keys: keys) }
                panels(table: table).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let scale = plan.colorScale { ColorScaleView(scene: scene, scale: scale) }
            if scene.options.showsNotes, !plan.notes.isEmpty {
                scene.appearance.text(plan.notes.joined(separator: " · "), .swatchCaption, scene.color(.muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let note = othersNote(width: width) {
                // The lines are broken already, and must not break again by a fraction of a point.
                scene.appearance.text(note, .swatchCaption, scene.color(.muted)).fixedSize()
            }
        }
    }

    @ViewBuilder private func panels(table: Bool) -> some View {
        if plan.panels.count == 1 {
            panel(0, table: table)
        } else {
            let columns = max(1, plan.panelColumns)
            VStack(spacing: 8) {
                ForEach(0..<((plan.panels.count + columns - 1) / columns), id: \.self) { row in
                    HStack(spacing: 12) {
                        ForEach(0..<columns, id: \.self) { column in
                            let index = row * columns + column
                            if index < plan.panels.count { panel(index, table: false) } else { Color.clear }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func panel(_ index: Int, table: Bool) -> some View {
        if finish == .plain, !table, !plan.makesRoom(index) {
            panel(index, plan.finished(index, .plain, width: 0, height: 0, showsTable: false) { _, _ in (0, 0) })
        } else {
            GeometryReader { geometry in
                panel(index, plan.finished(index, finish, width: Double(geometry.size.width), height: Double(geometry.size.height), keepsDashes: keys, showsTable: table, measure: scene.measure))
                    .frame(width: geometry.size.width, height: geometry.size.height)
            }
        }
    }

    private func panel(_ index: Int, _ finished: FinishedPanel) -> some View {
        PanelView(scene: scene, index: index, finished: finished, keys: keys, selection: $selection, viewport: $viewport, interactive: interactive, zoomable: zoomable)
    }
}

/// Arrow keys step through the items in input order. Escape clears the selection.
private struct KeyboardSelection: ViewModifier {
    let items: [ChartItem]
    @Binding var selection: ChartItem.ID?
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.focusable().onKeyPress(keys: [.leftArrow, .upArrow, .rightArrow, .downArrow, .home, .end, .escape]) { press in
                switch press.key {
                case .rightArrow, .downArrow: selection = ChartSelection.step(items, selection, by: 1)
                case .leftArrow, .upArrow: selection = ChartSelection.step(items, selection, by: -1)
                case .home: selection = items.first?.id
                case .end: selection = items.last?.id
                default: selection = nil
                }
                return .handled
            }
        } else {
            content
        }
    }
}

private struct KeyboardZoom: ViewModifier {
    @Binding var viewport: ChartViewport
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.onKeyPress(characters: CharacterSet(charactersIn: "+=-0")) { press in
                switch press.characters {
                case "+", "=": viewport = viewport.zoomed(by: 1.5)
                case "-": viewport = viewport.zoomed(by: 1 / 1.5)
                default: viewport = .whole
                }
                return .handled
            }
        } else {
            content
        }
    }
}

enum ChartSelection {
    static func step(_ items: [ChartItem], _ current: ChartItem.ID?, by offset: Int) -> ChartItem.ID? {
        guard !items.isEmpty else { return nil }
        guard let current, let i = items.firstIndex(where: { $0.id == current }) else { return offset > 0 ? items.first?.id : items.last?.id }
        return items[min(items.count - 1, max(0, i + offset))].id
    }
}

/// Swatches wrap onto further lines; a name is never cut.
struct LegendView: View {
    let scene: ChartScene
    let entries: [LegendEntry]
    let keys: Bool

    var body: some View {
        FlowLayout(spacing: 14, lineSpacing: 4) {
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                HStack(spacing: 6) {
                    swatch(entry)
                    scene.appearance.text(entry.label, .legendLabel, scene.color(.label))
                }
            }
        }
    }

    @ViewBuilder private func swatch(_ entry: LegendEntry) -> some View { LegendSwatch(scene: scene, entry: entry, keys: keys) }
}

struct LegendSwatch: View {
    let scene: ChartScene
    let entry: LegendEntry
    let keys: Bool

    @ViewBuilder var body: some View {
        let color = scene.color(entry.paint)
        switch entry.swatch {
        case .fill:
            // A key needs a wider swatch, or it would hide the colour.
            RoundedRectangle(cornerRadius: scene.marks?.corner(14, 14, tiled: true) ?? 0).fill(scene.swatch(entry.paint)).frame(width: keys && entry.key != nil ? 26 : 14, height: 14).overlay {
                if keys, let key = entry.key { scene.appearance.text(key, .legendLabel, scene.color(.label)).background(scene.color(.background).opacity(0.8)) }
            }
        case .line(let stroke):
            Path { $0.move(to: CGPoint(x: 0, y: 7)); $0.addLine(to: CGPoint(x: 24, y: 7)) }
                .stroke(color, style: scene.style(stroke)).frame(width: 24, height: 14)
        case .symbol(let symbol):
            SymbolShape(symbol: symbol).fill(color).frame(width: 9, height: 9)
        }
    }
}

/// The legend of a ring or a waffle: every part with its share, one under the other.
struct ShareList: View {
    let scene: ChartScene
    let shares: [Double]
    let keys: Bool

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 8) {
            ForEach(Array(zip(scene.plan.legend, shares).enumerated()), id: \.offset) { _, part in
                GridRow {
                    HStack(alignment: .center, spacing: 8) {
                        LegendSwatch(scene: scene, entry: part.0, keys: keys)
                        scene.appearance.text(part.0.label, .legendLabel, scene.color(.label)).lineLimit(2)
                    }
                    scene.appearance.text(scene.plan.numberFormat.string((part.1 * 1000).rounded() / 10) + " %", .legendLabel, scene.color(.muted))
                        .fixedSize().gridColumnAlignment(.trailing)
                }
            }
        }
    }
}

struct ColorScaleView: View {
    let scene: ChartScene
    let scale: ColorScale
    private let steps = 40

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 2) {
                LinearGradient(stops: (0...steps).map { i in
                    let t = Double(i) / Double(steps)
                    return Gradient.Stop(color: color(t), location: t)
                }, startPoint: .leading, endPoint: .trailing)
                .frame(height: 10)
                ZStack {
                    ForEach(Array(scale.ticks.enumerated()), id: \.offset) { i, tick in
                        scene.appearance.text(tick.label, .legendLabel, scene.color(scene.options.finish.refinesMarks ? .muted : .label))
                            .frame(maxWidth: .infinity, alignment: scale.ticks.count == 1 ? .center : i == 0 ? .leading : i == scale.ticks.count - 1 ? .trailing : .center)
                    }
                }
            }
            .frame(width: 200)
            scene.appearance.text(scale.title, .legendLabel, scene.color(.label))
        }
    }

    private func color(_ t: Double) -> SwiftUI.Color {
        let role: ColorRole = scale.kind == .diverging ? .diverging(t * 2 - 1) : .sequential(scale.lower == scale.upper ? 0.5 : t)
        // The gradient resolved when the scene was built, so sampling it cannot fail here.
        return (try? scene.appearance.theme.color(role)).map { SwiftUI.Color(chartRGB: $0) } ?? .clear
    }
}

struct FlowLayout: Layout {
    var spacing: Double
    var lineSpacing: Double

    private func rows(_ subviews: Subviews, _ width: Double) -> [(range: Range<Int>, height: Double)] {
        var out: [(Range<Int>, Double)] = []
        var start = 0, x = 0.0, height = 0.0
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if i > start, x + size.width > width {
                out.append((start..<i, height))
                (start, x, height) = (i, 0, 0)
            }
            x += size.width + spacing
            height = max(height, size.height)
        }
        if start < subviews.count { out.append((start..<subviews.count, height)) }
        return out
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = rows(subviews, width)
        var widest = 0.0, height = lineSpacing * Double(max(0, rows.count - 1))
        for row in rows {
            var length = spacing * Double(row.range.count - 1)
            for i in row.range { length += subviews[i].sizeThatFits(.unspecified).width }
            widest = max(widest, length)
            height += row.height
        }
        return CGSize(width: widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, bounds.width) {
            var x = bounds.minX
            for i in row.range {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }
}
