// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import Foundation

let json = """
{"selector": "keyed-measures/bar/vertical-category-column",
 "data": [{"category": "North", "value": 12}, {"category": "South", "value": 18}],
 "context": {"unit": "items", "categoryOrder": ["North", "South"]}}
"""
let plan = try ChartPlan(ChartRequest(json: Data(json.utf8)))
let appearance = try ChartAppearance(theme: ChartTheme(profile: .v1, context: .editorial))
let pdf = try ChartExport.pdf(ChartScene(plan: plan, appearance: appearance), size: CGSize(width: 480, height: 270))
let report = try PDFInspection(pdf)
guard report.pages == 1, report.rasters.isEmpty, !report.fonts.isEmpty, report.fonts.allSatisfy(\.embedded) else {
    fatalError("unexpected PDF: \(report)")
}
print("PDF with \(pdf.count) bytes, \(report.fonts.map(\.name).joined(separator: ", "))")
