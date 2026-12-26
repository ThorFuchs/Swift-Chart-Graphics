// SPDX-License-Identifier: Apache-2.0
import Accessibility
import ChartGraphicsCore
import SwiftUI

/// Summary, one element per item in input order, and an audio graph where both axes allow it.
struct ChartAccessibility: ViewModifier {
    /// More elements than this are unusable one by one. The summary and the table still hold every row.
    static let elementLimit = 500

    let plan: ChartPlan
    @Binding var selection: ChartItem.ID?
    let interactive: Bool
    @Binding var viewport: ChartViewport
    let zoomable: Bool

    func body(content: Content) -> some View {
        let base = content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: plan.summary))
            .accessibilityChildren {
                ForEach(plan.items.prefix(Self.elementLimit)) { item in
                    Rectangle()
                        .accessibilityLabel(Text(verbatim: item.label))
                        .accessibilityValue(Text(verbatim: item.value))
                        .accessibilityAddTraits(interactive && selection == item.id ? [.isSelected] : [])
                        .accessibilityAction { if interactive { selection = item.id } }
                }
            }
        if let descriptor = AudioGraph(plan) {
            zoom(base.accessibilityChartDescriptor(descriptor))
        } else {
            zoom(base)
        }
    }

    @ViewBuilder private func zoom(_ content: some View) -> some View {
        if zoomable {
            content.accessibilityZoomAction { action in viewport = viewport.zoomed(by: action.direction == .zoomIn ? 2 : 0.5) }
        } else {
            content
        }
    }
}

/// Swift Charts' audio graph for plans with one quantitative vertical axis.
public struct AudioGraph: AXChartDescriptorRepresentable {
    let plan: ChartPlan

    /// `nil` for maps, matrices, polar and prepared geometry, where sound would suggest a measured axis, for an axis with a break,
    /// and for two scales, because the graph has only one.
    public init?(_ plan: ChartPlan) {
        guard let panel = plan.panels.first, panel.valueBreak == nil, panel.trailing == nil, panel.y.isQuantitative, !panel.x.hidden, !plan.items.isEmpty else { return nil }
        self.plan = plan
    }

    public func makeChartDescriptor() -> AXChartDescriptor {
        let panel = plan.panels[0]
        var low = 0.0, high = 1.0
        if case .number(let a, let b) = panel.y.scale { (low, high) = (a, b) }
        let y = AXNumericDataAxisDescriptor(title: panel.y.title.isEmpty ? "Value" : panel.y.title, range: low...high, gridlinePositions: panel.y.ticks.map(\.value)) {
            plan.numberFormat.string($0)
        }
        let x: any AXDataAxisDescriptor
        switch panel.x.scale {
        case .category(let names): x = AXCategoricalDataAxisDescriptor(title: panel.x.title.isEmpty ? "Category" : panel.x.title, categoryOrder: names)
        case .number(let a, let b):
            let ticks = panel.x.ticks
            x = AXNumericDataAxisDescriptor(title: panel.x.title.isEmpty ? "Position" : panel.x.title, range: a...b, gridlinePositions: ticks.map(\.value)) { value in
                ticks.first { $0.value == value }?.label ?? plan.numberFormat.string(value)
            }
        }
        let series = plan.panels.indices.compactMap { index -> AXDataSeriesDescriptor? in
            let points = plan.items.filter { $0.panel == index }.compactMap { item -> AXDataPoint? in
                guard case .number(let v) = item.y else { return nil }
                switch item.x {
                case .category(let name): return AXDataPoint(x: name, y: v, additionalValues: [], label: item.label)
                case .number(let position): return AXDataPoint(x: position, y: v, additionalValues: [], label: item.label)
                }
            }
            return points.isEmpty ? nil : AXDataSeriesDescriptor(name: plan.panels[index].title ?? "Data", isContinuous: false, dataPoints: points)
        }
        return AXChartDescriptor(title: plan.selector, summary: plan.summary, xAxis: x, yAxis: y, additionalAxes: [], series: series)
    }
}

/// The accepted input as a table, in contract order. It uses the system's text size and scrolls.
public struct ChartTableView: View {
    private let table: ChartTable
    private let caption: String

    public init(_ plan: ChartPlan) {
        table = plan.table
        caption = plan.summary
    }

    public var body: some View {
        ScrollView([.horizontal, .vertical]) {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: caption).font(.callout).frame(maxWidth: 480, alignment: .leading)
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                    GridRow {
                        ForEach(Array(table.columns.enumerated()), id: \.offset) { Text(verbatim: $1).bold().accessibilityAddTraits(.isHeader) }
                    }
                    Divider()
                    ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { column, cell in
                                Text(verbatim: cell.isEmpty ? "–" : cell)
                                    .accessibilityLabel(Text(verbatim: "\(table.columns[column]): \(cell.isEmpty ? "no value" : cell)"))
                            }
                        }
                    }
                }
            }
            .padding()
        }
    }
}
