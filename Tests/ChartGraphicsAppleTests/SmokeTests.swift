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

/// The real view of every profile in every context, checked in its PDF. A PDF without any font has no text and fails.
@MainActor @Test(arguments: selectors()) func everyProfileDraws(_ selector: String) throws {
    for context in ChartTheme.Context.allCases {
        let scene = try GallerySamples.scene(selector, appearance: GalleryStyles.appearance(context))
        let frame = scene.plan.sourceFrame.pointSize
        let pdf = try PDFInspection(ChartExport.pdf(scene, size: CGSize(width: frame.width, height: frame.height)))
        let faces = !pdf.fonts.isEmpty && pdf.fonts.allSatisfy { $0.embedded && $0.name.hasSuffix("SourceSans3-Regular") }
        let placed = scene.log.panels.count == scene.plan.panels.count && scene.log.panels.values.allSatisfy { $0.deviation < 0.5 }
        #expect(pdf.pages == 1)
        #expect(pdf.width == frame.width && pdf.height == frame.height)
        #expect(faces, "\(pdf.fonts)")
        #expect(!pdf.text.isEmpty)
        #expect(pdf.rasters.count <= scene.plan.assets.count, "\(pdf.rasters)")
        #expect(placed, "\(scene.log.panels)")
        EvidenceLog.record("draws", selector, context, passed: pdf.pages == 1 && pdf.width == frame.width && pdf.height == frame.height
            && faces && placed && !pdf.text.isEmpty && pdf.rasters.count <= scene.plan.assets.count)
    }
}
