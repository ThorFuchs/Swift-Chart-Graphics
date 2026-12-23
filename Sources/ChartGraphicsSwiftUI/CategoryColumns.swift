// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import Charts
import SwiftUI

/// Preview of keyed-measures/bar/vertical-category-column.
public struct CategoryColumns: View {
    private let plan: ColumnPlan
    private let appearance: ChartAppearance

    public init(plan: ColumnPlan, appearance: ChartAppearance) {
        self.plan = plan
        self.appearance = appearance
    }

    private var line: StrokeStyle {
        StrokeStyle(lineWidth: appearance.theme.strokeWidthPoints)
    }

    public var body: some View {
        Chart {
            ForEach(plan.columns) { row in
                BarMark(x: .value("Category", row.category), y: .value(plan.unit, row.value))
                    .foregroundStyle(appearance.fill)
                    .accessibilityLabel(Text(verbatim: row.category))
                    .accessibilityValue(Text("\(row.value.formatted()) \(plan.unit)"))
            }
            if plan.showZeroRule {
                RuleMark(y: .value("Zero", 0.0))
                    .lineStyle(line)
                    .foregroundStyle(appearance.stroke)
            }
        }
        .chartXScale(domain: plan.columns.map(\.category))
        .chartYScale(domain: .automatic(includesZero: true))
        .chartXAxis {
            AxisMarks(values: plan.columns.map(\.category)) { tick in
                AxisValueLabel {
                    if let category = tick.as(String.self) {
                        Text(verbatim: category).font(appearance.axisFont).foregroundStyle(appearance.label)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { tick in
                if plan.grid && !(plan.showZeroRule && tick.as(Double.self) == 0) {
                    AxisGridLine(stroke: line).foregroundStyle(appearance.stroke)
                }
                AxisValueLabel {
                    if let number = tick.as(Double.self) {
                        Text(verbatim: number.formatted()).font(appearance.axisFont).foregroundStyle(appearance.label)
                    }
                }
            }
        }
        .background(appearance.background)
    }
}
