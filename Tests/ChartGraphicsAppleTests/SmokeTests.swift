// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import ChartGraphicsExport
import CoreGraphics
import DesignTokensCore
import Foundation
import Testing

@MainActor @Test func columnPDFInEveryContext() throws {
    let input = try ColumnPlan(data: [
        .init(category: "A", value: 3), .init(category: "B", value: -2)
    ], unit: "kg", categoryOrder: ["B", "A"])
    for mode in ChartTheme.Context.allCases {
        let style = try ChartTheme(profile: .v1, context: mode)
        let appearance = try ChartAppearance(theme: style)
        #expect(appearance.runs.count == 8)
        #expect(appearance.runs.allSatisfy { $0.sizePoints == 12 })
        let chart = CategoryColumns(plan: input, appearance: appearance)
        let size = CGSize(width: 480, height: 270)
        let data = try ChartPDF.render(chart, size: size)
        let provider = try #require(CGDataProvider(data: data as CFData))
        let pdf = try #require(CGPDFDocument(provider))
        #expect(pdf.numberOfPages == 1)
        let page = try #require(pdf.page(at: 1))
        #expect(page.getBoxRect(.mediaBox).size == size)
    }
}
