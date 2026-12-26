// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import CoreGraphics
import Foundation
import Testing

private func selectors() -> [String] { ((try? ChartProfile.catalog()) ?? []).map(\.id) }

/// The PDF page shows what the picture of the same scene shows. Set `CHART_PDF_COUNTS` to print the number for every profile.
@MainActor @Test(arguments: selectors()) func pdfShowsThePicture(_ selector: String) throws {
    for context in ChartTheme.Context.allCases {
        let scene = try GallerySamples.scene(selector, appearance: GalleryStyles.appearance(context))
        let (page, picture) = try PDFPicture.both(scene)
        let lost = page.unmatched(picture)
        if ProcessInfo.processInfo.environment["CHART_PDF_COUNTS"] != nil { print("pdf-count \(lost) \(selector) \(context)") }
        #expect(lost <= PDFPicture.allowedPixels, "\(selector) \(context): \(lost) pixels of the PDF and the picture have no counterpart")
        EvidenceLog.record("pdf-picture", selector, context, passed: lost <= PDFPicture.allowedPixels)
    }
}

/// The comparison notices a bar that is 3 % off, one missing label, one missing digit of an axis and content cut at the edge.
@MainActor @Test func pdfComparisonIsSensitive() throws {
    let name = "keyed-measures/bar/vertical-category-column"
    let appearance = try GalleryStyles.appearance(.standard)
    var request = try ChartRequest.example(name)
    let original = try PDFPicture.both(ChartScene(plan: ChartPlan(request), appearance: appearance, options: ChartOptions(finish: .plain)))
    #expect(original.page.unmatched(original.picture) <= PDFPicture.allowedPixels)

    var rows = try #require(request.data.arrayValue)
    var first = try #require(rows[0].objectValue)
    first["value"] = .number((first["value"]?.numberValue ?? 0) * 0.97)
    rows[0] = .object(first)
    request.data = .array(rows)
    let moved = try PDFPicture.both(ChartScene(plan: ChartPlan(request), appearance: appearance, options: ChartOptions(finish: .plain)))
    let bar = moved.page.unmatched(original.picture)
    #expect(bar > PDFPicture.allowedPixels, "a moved bar: \(bar)")

    // Every label of these plans in turn. The PDF lacks it, the picture shows it.
    for selector in ["indexed-series/waterfall/waterfall-contributions", "trees/tree/cluster-dendrogram"] {
        let plan = try ChartPlan(.example(selector))
        let picture = try PDFPicture.both(ChartScene(plan: plan, appearance: appearance, options: ChartOptions(finish: .plain))).picture
        var tried = 0
        for (l, layer) in plan.panels[0].layers.enumerated() {
            guard case .labels(let labels) = layer else { continue }
            for i in labels.indices {
                var panels = plan.panels, rest = labels
                rest.remove(at: i)
                panels[0].layers[l] = .labels(rest)
                let one = ChartPlan(selector: plan.selector, family: plan.family, sourceFrame: plan.sourceFrame, panels: panels, panelColumns: plan.panelColumns,
                                    legend: plan.legend, colorScale: plan.colorScale, notes: plan.notes, diagnostics: plan.diagnostics,
                                    items: plan.items, table: plan.table, summary: plan.summary, numberFormat: plan.numberFormat)
                let lost = try PDFPicture.both(ChartScene(plan: one, appearance: appearance, options: ChartOptions(finish: .plain))).page.unmatched(picture)
                #expect(lost > PDFPicture.allowedPixels, "\(selector) without \(labels[i].text): \(lost)")
                tried += 1
            }
        }
        #expect(tried > 2)
    }

    // The digits of the value axis stand left of the plot, the note and the axis names at the lower edge.
    let scene = try ChartScene(plan: ChartPlan(.example(name)), appearance: appearance, options: ChartOptions(finish: .plain))
    let size = CGSize(width: 480, height: 270), data = try ChartExport.pdf(scene, size: size)
    let plot = try #require(scene.log.panels[0]?.pageFrame)
    let digit = CGRect(x: 0, y: plot.maxY - 8, width: plot.x - 2, height: 16)
    let cut = CGRect(x: 0, y: 0, width: plot.x - 6, height: 270)
    for (what, area) in [("the lowest number of the axis", digit), ("the left edge", cut)] {
        let lost = try PDFPicture.page(data, size: size, erased: area).unmatched(original.picture)
        #expect(lost > PDFPicture.allowedPixels, "without \(what): \(lost)")
    }
}

/// Closing the seams of a stack moves none of its outer edges, in both directions and for negative values.
/// A bar in a layer of its own has no neighbour, so it is drawn at its plain bounds. An edge that is one point off would change at least 60 pixels.
@MainActor @Test func seamsKeepTheOuterEdges() throws {
    let appearance = try GalleryStyles.appearance(.standard)
    var negative = try ChartRequest.example("keyed-measures/bar/diverging-stacked-bar")
    negative.data = .array(try #require(negative.data.arrayValue).map { row in
        var fields = try #require(row.objectValue)
        fields["value"] = .number(-abs(fields["value"]?.numberValue ?? 0))
        return .object(fields)
    })
    for request in try [negative, .example("keyed-measures/bar/stacked-absolute-column"), .example("keyed-measures/bar/horizontal-stacked-composition")] {
        let plan = try ChartPlan(request)
        var panels = plan.panels
        panels[0].layers = panels[0].layers.flatMap { layer -> [Layer] in
            guard case .bars(let bars, let horizontal) = layer else { return [layer] }
            return bars.map { .bars([$0], horizontal: horizontal) }
        }
        let plain = ChartPlan(selector: plan.selector, family: plan.family, sourceFrame: plan.sourceFrame, panels: panels, panelColumns: plan.panelColumns,
                              legend: plan.legend, colorScale: plan.colorScale, notes: plan.notes, diagnostics: plan.diagnostics,
                              items: plan.items, table: plan.table, summary: plan.summary, numberFormat: plan.numberFormat)
        let closed = try PDFPicture.both(ChartScene(plan: plan, appearance: appearance, options: ChartOptions(finish: .plain))), open = try PDFPicture.both(ChartScene(plan: plain, appearance: appearance, options: ChartOptions(finish: .plain)))
        for (a, b) in [(closed.page, open.page), (closed.picture, open.picture)] {
            #expect(a.largestStep(b) > 0, "\(plan.selector): no seam was closed")
            let change = a.paper - b.paper
            #expect(abs(change) <= 40, "\(plan.selector): \(change) more pixels of paper")
        }
    }
}

@MainActor enum PDFPicture {
    /// Pixels without a counterpart that antialiasing alone may leave. The worst profile has 4, the smallest missing label 33.
    static let allowedPixels = 12

    static func both(_ scene: ChartScene) throws -> (page: Pixels, picture: Pixels) {
        let frame = scene.plan.sourceFrame.pointSize, size = CGSize(width: frame.width, height: frame.height)
        return try (page(ChartExport.pdf(scene, size: size), size: size), Pixels(ChartExport.image(scene, size: size)))
    }

    /// The first page at one pixel per point on white paper, so that a missing page background shows as well.
    static func page(_ data: Data, size: CGSize, erased: CGRect? = nil) throws -> Pixels {
        guard let provider = CGDataProvider(data: data as CFData), let page = CGPDFDocument(provider)?.page(at: 1),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw ChartExportError.missingContext }
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        context.drawPDFPage(page)
        if let erased, let corner = context.makeImage() {
            let pixels = try Pixels(corner)
            let c = (0..<3).map { CGFloat(pixels.bytes[$0]) / 255 }
            context.setFillColor(CGColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1))
            context.fill(CGRect(x: erased.minX, y: size.height - erased.maxY, width: erased.width, height: erased.height))
        }
        guard let image = context.makeImage() else { throw ChartExportError.missingContext }
        return try Pixels(image)
    }
}

extension Pixels {
    /// The number of pixels with the colour of the corner.
    var paper: Int {
        stride(from: 0, to: bytes.count, by: 4).count { bytes[$0] == bytes[0] && bytes[$0 + 1] == bytes[1] && bytes[$0 + 2] == bytes[2] }
    }

    /// The largest difference between the mean colours of squares at the same place, or `nil` for pictures of different sizes.
    func farthestSquare(_ other: Pixels, side: Int) -> Int? {
        guard width == other.width, height == other.height else { return nil }
        var far = 0
        for top in stride(from: 0, through: height - side, by: side) {
            for left in stride(from: 0, through: width - side, by: side) {
                for channel in 0..<3 {
                    var sum = 0
                    for y in top..<top + side {
                        for x in left..<left + side {
                            let i = (y * width + x) * 4 + channel
                            sum += Int(bytes[i]) - Int(other.bytes[i])
                        }
                    }
                    far = max(far, abs(sum) / (side * side))
                }
            }
        }
        return far
    }

    /// The number of pixels, in either picture, whose colour lies outside the range of colours that the other picture has
    /// within one pixel of the same place. Edges and letters that are only smoothed in another way pass, moved or missing ones do not.
    /// The range is widened by two fifths of itself, because one renderer draws thin lines heavier than the other, and by 6 of 255
    /// where everything around is flat. So even a pale grid line has to be there. `flat` widens that for gradients, whose steps
    /// lie at other places in a PDF.
    func unmatched(_ other: Pixels, flat: Int = 6) -> Int {
        guard width == other.width, height == other.height else { return width * height }
        return lost(in: other, flat) + other.lost(in: self, flat)
    }

    private func lost(in other: Pixels, _ flat: Int) -> Int {
        var count = 0
        bytes.withUnsafeBufferPointer { a in
            other.bytes.withUnsafeBufferPointer { b in
                for y in 0..<height {
                    for x in 0..<width {
                        let i = (y * width + x) * 4
                        // Most pixels are equal, and equal ones have a counterpart.
                        if a[i] == b[i], a[i + 1] == b[i + 1], a[i + 2] == b[i + 2] { continue }
                        var outside = false
                        for c in 0..<3 where !outside {
                            var low = 255, high = 0
                            for v in max(0, y - 1)...min(height - 1, y + 1) {
                                for u in max(0, x - 1)...min(width - 1, x + 1) {
                                    let value = Int(b[(v * width + u) * 4 + c])
                                    (low, high) = (min(low, value), max(high, value))
                                }
                            }
                            let tolerance = flat + (high - low) * 2 / 5
                            outside = Int(a[i + c]) < low - tolerance || Int(a[i + c]) > high + tolerance
                        }
                        if outside { count += 1 }
                    }
                }
            }
        }
        return count
    }
}
