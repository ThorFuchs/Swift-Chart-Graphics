// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import CoreGraphics
import Foundation
import Testing

private func selectors() -> [String] { ((try? ChartProfile.catalog()) ?? []).map(\.id) }

/// The real view of every profile in every context, checked in its PDF.
@MainActor @Test(arguments: selectors()) func everyProfileDraws(_ selector: String) throws {
    for context in ChartTheme.Context.allCases {
        let scene = try GallerySamples.scene(selector, appearance: GalleryStyles.appearance(context))
        let frame = scene.plan.sourceFrame.pointSize
        let pdf = try PDFInspection(ChartExport.pdf(scene, size: CGSize(width: frame.width, height: frame.height)))
        #expect(pdf.pages == 1)
        #expect(pdf.width == frame.width && pdf.height == frame.height)
        #expect(pdf.fonts.allSatisfy { $0.embedded && $0.name.contains("SourceSans3") }, "\(pdf.fonts)")
        #expect(pdf.rasters.count <= scene.plan.assets.count, "\(pdf.rasters)")
        #expect(scene.log.panels.count == scene.plan.panels.count)
        for panel in scene.log.panels.values { #expect(panel.deviation < 0.5, "\(panel)") }
    }
}
