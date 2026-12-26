// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsStyles
@testable import ChartGraphicsSwiftUI
import SwiftUI
import Testing

private func selectors() -> [String] {
    ((try? ChartProfile.catalog()) ?? []).map(\.id).filter { (try? ChartPlan(.example($0)))?.isZoomable == true }
}

@MainActor private func picture(_ view: ChartView, _ size: CGSize) throws -> Pixels {
    let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
    renderer.scale = 1
    renderer.isOpaque = true
    return try Pixels(#require(renderer.cgImage))
}

/// The same chart without its data: axes, titles, legend and notes stay where they are.
private func bare(_ plan: ChartPlan) -> ChartPlan {
    let panels = plan.panels.map { panel in
        var out = panel
        out.layers = panel.layers.compactMap { layer in
            guard case .sectors(let sectors) = layer else { return nil }
            return .sectors(sectors.map { var s = $0; s.paint = Paint(.background); s.key = nil; return s })
        }
        return out
    }
    return ChartPlan(selector: plan.selector, family: plan.family, sourceFrame: plan.sourceFrame, panels: panels, panelColumns: plan.panelColumns,
                     legend: plan.legend, colorScale: plan.colorScale, notes: plan.notes, diagnostics: plan.diagnostics,
                     items: plan.items, table: plan.table, summary: plan.summary, numberFormat: plan.numberFormat)
}

/// Zoomed marks end at the edge of the plot, at two sizes and two places. Outside the plots the picture equals a chart without data.
@MainActor @Test(arguments: selectors()) func zoomedMarksStayInThePlot(_ selector: String) throws {
    let appearance = try GalleryStyles.appearance(.standard), plan = try ChartPlan(.example(selector))
    let options = ChartOptions(redundancyKeys: true, finish: .plain)
    let full = try ChartScene(plan: plan, appearance: appearance, options: options, assets: GallerySamples.assets(for: plan))
    let empty = try ChartScene(plan: bare(plan), appearance: appearance, options: options)
    for size in [CGSize(width: 480, height: 270), CGSize(width: 800, height: 600)] {
        for place in [PlanPoint(0.2, 0.3), PlanPoint(0.9, 0.7)] {
            let view = ChartViewport.whole.zoomed(by: 3, at: place)
            let drawn = try picture(ChartView(full, viewport: view), size), plain = try picture(ChartView(empty, viewport: view), size)
            // Swift Charts rounds the size of a plot to whole points and cuts its marks there. The scales end up to a point
            // earlier, and a pixel that the cut crosses is coloured in part. So a pixel is outside when it begins beyond that point.
            let frames = full.log.panels.values.map(\.pageFrame)
            #expect(frames.count == plan.panels.count)
            #expect(full.log.panels.values.allSatisfy { $0.deviation < 0.5 }, "\(selector): \(full.log.panels.values.map(\.deviation))")
            var outside = 0, farthest = 0.0
            for y in 0..<drawn.height {
                for x in 0..<drawn.width {
                    let i = (y * drawn.width + x) * 4
                    guard (0..<3).contains(where: { abs(Int(drawn.bytes[i + $0]) - Int(plain.bytes[i + $0])) > 8 }) else { continue }
                    let p = PlanRect(x: Double(x), y: Double(y), width: 1, height: 1)
                    let beyond = frames.map { max($0.x - p.maxX, p.x - $0.maxX, $0.y - p.maxY, p.y - $0.maxY) }.min() ?? 0
                    if beyond >= 1 { outside += 1 }
                    farthest = max(farthest, beyond)
                }
            }
            #expect(outside == 0, "\(selector) at \(size): \(outside) pixels of marks lie outside the plot, up to \(farthest) points from \(frames)")
        }
    }
}

/// The marks of these charts really reach the edge when they are zoomed, so the test above sees a cut and not an empty plot.
@MainActor @Test(arguments: [
    "keyed-measures/polar-area/radial-rose-area", "multivariate-observations/radar/radar-profile", "sample-populations/density/violin-density",
    "keyed-measures/composition/radial-part-to-whole", "keyed-measures/bar/vertical-category-column",
]) func zoomCutsMarks(_ selector: String) throws {
    let appearance = try GalleryStyles.appearance(.standard), plan = try ChartPlan(.example(selector)), size = CGSize(width: 480, height: 270)
    // The refined finish chooses its axes and legend by the marks, so a chart without them has others.
    let options = ChartOptions(finish: .plain)
    let full = try ChartScene(plan: plan, appearance: appearance, options: options), empty = try ChartScene(plan: bare(plan), appearance: appearance, options: options)
    let view = ChartViewport.whole.zoomed(by: 3)
    let drawn = try picture(ChartView(full, viewport: view), size), plain = try picture(ChartView(empty, viewport: view), size)
    let f = try #require(full.log.panels[0]).pageFrame
    var edge = 0
    for y in Int(f.y.rounded(.up))..<Int(f.maxY) {
        for x in Int(f.x.rounded(.up))..<Int(f.maxX) where Double(x) < f.x + 3 || Double(x) > f.maxX - 4 || Double(y) < f.y + 3 || Double(y) > f.maxY - 4 {
            let i = (y * drawn.width + x) * 4
            if (0..<3).contains(where: { abs(Int(drawn.bytes[i + $0]) - Int(plain.bytes[i + $0])) > 8 }) { edge += 1 }
        }
    }
    #expect(edge > 20, "\(selector): \(edge)")
}

/// The whole viewport is the exported drawing, and zooming changes neither the plan nor an export.
@MainActor @Test func zoomIsTransient() throws {
    let size = CGSize(width: 480, height: 270)
    let scene = try GallerySamples.scene("multivariate-observations/scatter/xy-scatter", appearance: GalleryStyles.appearance(.standard))
    let before = try Pixels(ChartExport.image(scene, size: size)), key = try scene.renderKey(size: size, output: "pdf")
    let zoomed = try picture(ChartView(scene, viewport: .whole.zoomed(by: 4)), size)
    #expect(zoomed.largestStep(before) > 100)
    #expect(try picture(ChartView(scene, viewport: .whole), size).largestStep(before) <= 1)
    #expect(try Pixels(ChartExport.image(scene, size: size)).largestStep(before) <= 1)
    #expect(try scene.renderKey(size: size, output: "pdf") == key)
}

/// A selected item outside the visible part has no ring at the edge.
@MainActor @Test func hiddenSelectionHasNoRing() throws {
    let size = CGSize(width: 480, height: 270)
    let scene = try GallerySamples.scene("multivariate-observations/scatter/xy-scatter", appearance: GalleryStyles.appearance(.standard))
    let first = try #require(scene.plan.items.first), last = try #require(scene.plan.items.last)
    let view = ChartViewport.whole.zoomed(by: 6).revealing(try #require(scene.plan.place(of: last)))
    func picture(_ id: Int?) throws -> Pixels {
        let renderer = ImageRenderer(content: ChartView(scene, selection: .constant(id), viewport: .constant(view)).frame(width: size.width, height: size.height))
        renderer.isOpaque = true
        return try Pixels(#require(renderer.cgImage))
    }
    let none = try picture(nil)
    #expect(try picture(last.id).largestStep(none) > 100)
    #expect(try picture(first.id).largestStep(none) <= 1)
}
