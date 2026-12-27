// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
@testable import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import Testing

#if os(macOS)
import AppKit

/// macOS 27.0 rounds some layouts of a test process to other half points than 27.3. Those profiles have their own reviewed
/// picture `NAME.macOS-27.0.png`, compared just as strictly. Every other system uses `NAME.png`.
private func reference(_ folder: URL, _ name: String) -> URL {
    let system = ProcessInfo.processInfo.operatingSystemVersion
    let own = folder.appending(path: "\(name).macOS-\(system.majorVersion).\(system.minorVersion).png")
    return FileManager.default.fileExists(atPath: own.path) ? own : folder.appending(path: "\(name).png")
}

private func selectors() -> [String] { ((try? ChartProfile.catalog()) ?? []).map(\.id) }

/// Compares every profile with its reviewed pictures, 480 × 270 pt at one pixel per point: every theme,
/// and the redundancy keys where the legend has any.
/// Set `CHART_DIFFS` to a folder to receive the picture and the difference of every failure.
@MainActor @Test(arguments: selectors()) func baseline(_ selector: String) throws {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Baselines/\(selector)")
    var scenes = try ChartTheme.Context.allCases.map { ($0.rawValue, try GallerySamples.scene(selector, appearance: GalleryStyles.appearance($0))) }
    if scenes[0].1.plan.legend.contains(where: { $0.key != nil }) {
        scenes.append(("keys", try GallerySamples.scene(selector, appearance: GalleryStyles.appearance(.standard), options: ChartOptions(redundancyKeys: true, finish: .plain))))
    }
    for (name, scene) in scenes {
        let reference = reference(folder, name)
        let frame = scene.plan.sourceFrame.pointSize
        let image = try ChartExport.image(scene, size: CGSize(width: frame.width, height: frame.height))
        let source = CGImageSourceCreateWithURL(reference as CFURL, nil)
        guard let expected = source.flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) }) else {
            Issue.record("no baseline for \(selector) \(name)")
            try keep(image, selector, name)
            continue
        }
        let a = try Pixels(expected), b = try Pixels(image)
        // The share alone would forgive one missing label.
        let share = a.difference(b), lost = a.unmatched(b)
        #expect(share <= Pixels.allowedShare, "\(selector) \(name): \(share * 100) % of the pixels differ, \(surroundings(scene))")
        #expect(lost <= PDFPicture.allowedPixels, "\(selector) \(name): \(lost) pixels have no counterpart")
        let passed = share <= Pixels.allowedShare && lost <= PDFPicture.allowedPixels
        if !passed { try keep(image, selector, name) }
        EvidenceLog.record("baseline", selector, picture: name, passed: passed, file: reference)
    }
}

/// The rounded look, for one profile of every kind of mark. All others are drawn too, and their marks are measured in `marksMeetTheTransform`.
private let roundedPictures = [
    "keyed-measures/bar/grouped-column", "keyed-measures/bar/stacked-absolute-column", "keyed-measures/bar/diverging-stacked-bar",
    "indexed-grids/heatmap-records/categorical-heatmap", "sample-populations/histogram/sample-frequency-histogram",
    "trees/hierarchy-layout/treemap", "trees/hierarchy-layout/radial-hierarchy", "keyed-measures/composition/radial-part-to-whole",
    "multivariate-observations/scatter/grouped-scatter",
]
@MainActor @Test(arguments: selectors()) func roundedPicture(_ selector: String) throws {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "RoundedBaselines/\(selector)")
    for context in [ChartTheme.Context.standard, .midnight] {
        let name = "rounded-\(context.rawValue)"
        let scene = try GallerySamples.scene(selector, appearance: GalleryStyles.appearance(context, profile: .rounded, scales: .v1))
        let frame = scene.plan.sourceFrame.pointSize
        let image = try ChartExport.image(scene, size: CGSize(width: frame.width, height: frame.height))
        guard roundedPictures.contains(selector) else {
            try keep(image, selector, name)
            continue
        }
        let source = CGImageSourceCreateWithURL(reference(folder, name) as CFURL, nil)
        guard let expected = source.flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) }) else {
            Issue.record("no baseline for \(selector) \(name)")
            try keep(image, selector, name)
            continue
        }
        let share = try Pixels(expected).difference(Pixels(image)), lost = try Pixels(expected).unmatched(Pixels(image))
        #expect(share <= Pixels.allowedShare && lost <= PDFPicture.allowedPixels, "\(selector) \(name): \(share * 100) %, \(lost) pixels, \(surroundings(scene))")
        try keep(image, selector, name)
    }
}

/// The accepted look, which is the default: the refined finish in the rounded profile, on the example of every contract.
/// The PDF shows the same, with its text as text and nothing but the pictures of the host as pixels.
/// One profile of every kind has a reviewed picture, 640 × 400 pt.
private let refinedPictures = roundedPictures + [
    "indexed-series/line/numeric-multiseries-line", "indexed-series/waterfall/waterfall-contributions", "keyed-measures/bar/horizontal-ranked-bar",
    "sample-populations/box/grouped-sample-boxplot", "sample-populations/density/violin-density", "multivariate-observations/radar/radar-profile",
]
@MainActor @Test(arguments: selectors()) func refinedPicture(_ selector: String) throws {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "RefinedBaselines/\(selector)")
    let size = CGSize(width: 640, height: 400)
    for context in [ChartTheme.Context.standard, .midnight] {
        let name = "refined-\(context.rawValue)"
        let scene = try GallerySamples.contractScene(selector, appearance: GalleryStyles.appearance(context, profile: .rounded))
        let isDefault = scene.options.finish == .refined && !scene.options.showsNotes
        #expect(isDefault)
        let image = try ChartExport.image(scene, size: size), data = try ChartExport.pdf(scene, size: size)
        let page = try PDFPicture.page(data, size: size), drawn = try Pixels(image), pdf = try PDFInspection(data)
        let lost = page.unmatched(drawn, flat: 12)
        #expect(lost <= PDFPicture.allowedPixels, "\(selector) \(name): \(lost) pixels of the PDF and the picture have no counterpart")
        let readable = !pdf.text.isEmpty && !pdf.fonts.isEmpty && pdf.fonts.allSatisfy { $0.embedded && $0.name.contains("Inter") }
        #expect(readable, "\(selector): \(pdf.fonts)")
        #expect(pdf.rasters.count <= scene.plan.assets.count, "\(selector): \(pdf.rasters)")
        EvidenceLog.record("refined", selector, context, passed: isDefault && lost <= PDFPicture.allowedPixels && readable && pdf.rasters.count <= scene.plan.assets.count)
        try keep(image, selector, name)
        guard refinedPictures.contains(selector) else { continue }
        let reference = reference(folder, name), source = CGImageSourceCreateWithURL(reference as CFURL, nil)
        guard let expected = source.flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) }) else {
            Issue.record("no baseline for \(selector) \(name)")
            EvidenceLog.record("refined-picture", selector, context, passed: false)
            continue
        }
        let before = try Pixels(expected), share = before.difference(drawn), gone = before.unmatched(drawn)
        let passed = share <= Pixels.allowedShare && gone <= PDFPicture.allowedPixels
        EvidenceLog.record("refined-picture", selector, context, passed: passed, file: reference)
        #expect(passed, "\(selector) \(name): \(share * 100) %, \(gone) pixels, \(surroundings(scene))")
    }
}

/// Long numbers on both axes stay readable in the picture and the PDF. The picture is kept for a look at it, there is no baseline.
@MainActor @Test(arguments: ["multivariate-observations/scatter/xy-scatter", "keyed-measures/bar/vertical-category-column"]) func longNumbersFitTheAxis(_ selector: String) throws {
    var request = try ChartRequest.example(selector)
    let rows = try #require(request.data.arrayValue)
    request.data = .array(rows.map { row in
        .object((row.objectValue ?? [:]).mapValues { value in value.numberValue.map { .number(1_000_000.25 + $0 / 100) } ?? value })
    })
    let scene = try ChartScene(plan: ChartPlan(request), appearance: GalleryStyles.appearance(.standard), options: ChartOptions(finish: .plain))
    let size = CGSize(width: 480, height: 270)
    let image = try ChartExport.image(scene, size: size)
    try keep(image, "long-numbers/" + selector, "standard")
    let text = try PDFInspection(ChartExport.pdf(scene, size: size)).text
    let ticks = scene.plan.panels[0].y.ticks.map(\.label)
    #expect(Set(ticks).count == ticks.count)
    #expect(ticks.allSatisfy { text.contains($0) }, "\(ticks) in \(text)")
    let pixels = try Pixels(image)
    let cut = (0..<pixels.height).filter { y in (0..<3).contains { pixels.bytes[y * pixels.width * 4 + $0] != pixels.bytes[$0] } }
    #expect(cut.isEmpty, "\(selector): something touches the left edge")
}

/// The columns of a Marimekko chart keep upright names. Narrow ones have a number, which the line below the plot explains.
@MainActor @Test(arguments: ["sechs-gruppen", "elf-gruppen"]) func narrowColumnsHaveFootnotes(_ name: String) throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let request = try ChartRequest(json: Data(contentsOf: root.appending(path: "Examples/Pilot/50-marimekko--\(name).json")))
    let size = CGSize(width: 640, height: 400)
    for context in [ChartTheme.Context.standard, .midnight] {
        let scene = try ChartScene(plan: ChartPlan(request), appearance: GalleryStyles.appearance(context, profile: .rounded))
        try keep(ChartExport.image(scene, size: size, scale: 2), "footnotes/" + name, context.rawValue)
        #expect(scene.log.panels[0]?.axisLabels == .horizontal)
        let words = Set(try PDFInspection(ChartExport.pdf(scene, size: size)).text.split { $0.isWhitespace })
        let groups = Set(scene.plan.table.rows.map { $0[scene.plan.table.columns.firstIndex(of: "group") ?? 0] })
        #expect(groups.allSatisfy { $0.split(separator: " ").allSatisfy { words.contains($0) } }, "\(words)")
    }
}

@MainActor private func keep(_ image: CGImage, _ selector: String, _ name: String) throws {
    guard let target = ProcessInfo.processInfo.environment["CHART_DIFFS"] else { return }
    let out = URL(fileURLWithPath: target).appending(path: selector)
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    try ChartExport.png(image).write(to: out.appending(path: "\(name).png"))
}

/// What a layout may depend on besides the plan. A failure on another machine names it, so nobody has to guess.
@MainActor private func surroundings(_ scene: ChartScene) -> String {
    let probe = ScaleProbe()
    let renderer = ImageRenderer(content: probe)
    _ = renderer.cgImage
    let screens = NSScreen.screens.map { "\($0.frame.size) at \($0.backingScaleFactor)" }
    let panels = scene.log.panels.sorted { $0.key < $1.key }.map { "\($0.value.pageFrame)" }
    return "\(ProcessInfo.processInfo.operatingSystemVersionString), screens \(screens), layout scale \(probe.seen.scale), plots \(panels)"
}

private struct ScaleProbe: View {
    @MainActor final class Seen { var scale: CGFloat = 0 }
    @Environment(\.displayScale) private var scale
    let seen = Seen()

    var body: some View {
        let _ = seen.scale = scale
        SwiftUI.Color.clear.frame(width: 1, height: 1)
    }
}
#endif

/// Signs beside digits and capitals stay text in the default look, in the numbers of the chart and in names of the host.
@MainActor @Test func signsStayTextInThePDF() throws {
    let names = ["1694-11-21", "12:30", "3–5", "(A)", "C+D"]
    let request = ChartRequest(selector: "keyed-measures/bar/vertical-category-column",
                               data: .array(zip(names, [12.5, -8, 4, -20.25, 3]).map { ["category": .string($0), "value": .number($1)] }),
                               context: ["unit": "count", "categoryOrder": .array(names.map { .string($0) })])
    for context in [ChartTheme.Context.standard, .midnight] {
        let appearance = try GalleryStyles.appearance(context, profile: .rounded), size = CGSize(width: 640, height: 400)
        let own = try PDFInspection(ChartExport.pdf(ChartScene(plan: ChartPlan(request), appearance: appearance), size: size)).text
        for word in names + ["\u{2212}8", "\u{2212}20.25"] { #expect(own.contains(word), "\(word) in \(own)") }
        let steps = try GallerySamples.contractScene("indexed-series/waterfall/waterfall-contributions", appearance: appearance)
        let text = try PDFInspection(ChartExport.pdf(steps, size: size)).text
        for word in ["+85", "+40", "\u{2212}110", "\u{2212}35"] { #expect(text.contains(word), "\(word) in \(text)") }
    }
}

/// An image that the system leaves empty is drawn again on another way, which gives the same chart.
@MainActor @Test func anEmptyImageIsNoticed() throws {
    let scene = try GallerySamples.scene("keyed-measures/bar/vertical-category-column", appearance: GalleryStyles.appearance(.midnight))
    let size = CGSize(width: 480, height: 270)
    let empty = try #require(CGContext(data: nil, width: 480, height: 270, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage())
    #expect(ChartExport.isUntouched(empty))
    let image = try ChartExport.image(scene, size: size), again = try ChartExport.bitmap(scene, size: size, scale: 1)
    #expect(!ChartExport.isUntouched(image) && !ChartExport.isUntouched(again))
    // Only the edges of the letters may differ.
    #expect(try Pixels(image).difference(Pixels(again)) < 0.02)
}

/// The comparison itself notices a moved bar and forgives antialiasing.
@MainActor @Test func comparisonIsSensitive() throws {
    let name = "keyed-measures/bar/vertical-category-column"
    let appearance = try GalleryStyles.appearance(.standard), size = CGSize(width: 480, height: 270)
    var request = try ChartRequest.example(name)
    let original = try Pixels(ChartExport.image(ChartScene(plan: ChartPlan(request), appearance: appearance), size: size))
    #expect(original.difference(original) == 0)
    var rows = try #require(request.data.arrayValue)
    var first = try #require(rows[0].objectValue)
    first["value"] = .number((first["value"]?.numberValue ?? 0) * 0.9)
    rows[0] = .object(first)
    request.data = .array(rows)
    let moved = try Pixels(ChartExport.image(ChartScene(plan: ChartPlan(request), appearance: appearance), size: size))
    #expect(original.difference(moved) > Pixels.allowedShare)
}

struct Pixels {
    /// A pixel differs when one channel differs by more than this.
    static let tolerance = 24
    static let allowedShare = 0.001

    let width: Int, height: Int
    let bytes: [UInt8]

    init(_ image: CGImage) throws {
        (width, height) = (image.width, image.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let size = CGRect(x: 0, y: 0, width: width, height: height), row = width * 4, w = width, h = height
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: row, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: size)
            return true
        }
        guard drawn else { throw ChartExportError.missingContext }
        self.bytes = bytes
    }

    /// The largest difference of any channel of any pixel, 255 for another size.
    func largestStep(_ other: Pixels) -> Int {
        guard width == other.width, height == other.height else { return 255 }
        return zip(bytes, other.bytes).map { abs(Int($0) - Int($1)) }.max() ?? 0
    }

    func difference(_ other: Pixels) -> Double {
        guard width == other.width, height == other.height else { return 1 }
        var count = 0
        bytes.withUnsafeBufferPointer { a in
            other.bytes.withUnsafeBufferPointer { b in
                for i in stride(from: 0, to: a.count, by: 4) {
                    let far = abs(Int(a[i]) - Int(b[i])) > Self.tolerance || abs(Int(a[i + 1]) - Int(b[i + 1])) > Self.tolerance
                        || abs(Int(a[i + 2]) - Int(b[i + 2])) > Self.tolerance || abs(Int(a[i + 3]) - Int(b[i + 3])) > Self.tolerance
                    if far { count += 1 }
                }
            }
        }
        return Double(count) / Double(width * height)
    }
}
