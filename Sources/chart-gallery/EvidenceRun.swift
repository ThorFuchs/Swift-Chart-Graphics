// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import CoreGraphics
import CryptoKit
import Foundation

/// Draws every contract example in every theme and writes down what came out. It judges nothing;
/// `Scripts/build-evidence.py` compares the result with the input. A failure is written down too and does not stop the others.
@MainActor
enum EvidenceRun {
    struct Entry: Codable {
        var selector: String
        var context: String
        /// Why nothing could be drawn. Everything below is missing then.
        var failure: String?
        var drawing: Drawing?
    }
    struct Drawing: Codable {
        var pdf: PDFInspection
        var pdfBytes: Int
        /// Digests of the files beside this report.
        var pdfSHA256: String
        var pngSHA256: String
        var width: Double
        var height: Double
        var planMilliseconds: Double
        var pdfMilliseconds: Double
        var imageMilliseconds: Double
        var panels: [PanelResult]
        /// Pixels within two points of the edge that differ from the background. Anything there would be cut off.
        var edgePixels: Int
        /// The legend has letters for readers who cannot tell the colours apart, so `keys.png` differs from `standard.png`.
        var redundancyKeys: Bool
        var audioGraph: Bool
        var renderKey: String
    }
    struct PanelResult: Codable {
        var deviation: Double
        var omittedLabels: [String]
        var shortenedNames: [String]
        /// Every how many labels of the horizontal axis one is drawn.
        var labelStep: Int
        var axisLabels: String
    }
    struct Report: Codable {
        var version = 2
        var system: String
        var target = "macOS"
        var styleRevision: String
        var rendererVersion: String
        /// The verified face behind every typography role, for each theme.
        var faces: [String: [String]]
        var peakMemoryBytes: Int
        var entries: [Entry]
    }

    static func render(to root: URL) throws {
        let files = FileManager.default
        var entries: [Entry] = []
        var faces: [String: [String]] = [:]
        for context in ChartTheme.Context.allCases {
            faces[context.rawValue] = try GalleryStyles.appearance(context).runs.map { "\($0.role) \($0.face.postScriptName) \($0.face.sha256) \($0.sizePoints) pt" }
        }
        for profile in try ChartProfile.catalog() {
            let folder = root.appending(path: profile.id, directoryHint: .isDirectory)
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            for context in ChartTheme.Context.allCases {
                do {
                    entries.append(Entry(selector: profile.id, context: context.rawValue, drawing: try draw(profile.id, context, to: folder)))
                } catch {
                    entries.append(Entry(selector: profile.id, context: context.rawValue, failure: "\(error)"))
                }
            }
        }
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let report = Report(system: ProcessInfo.processInfo.operatingSystemVersionString, styleRevision: ChartTheme.styleRevision,
                            rendererVersion: ChartScene.rendererVersion, faces: faces, peakMemoryBytes: Int(usage.ru_maxrss), entries: entries)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(report).write(to: root.appending(path: "report.json"))
        let failed = entries.filter { $0.failure != nil }
        for entry in failed { print("\(entry.selector) \(entry.context): \(entry.failure ?? "")") }
        print("\(entries.count - failed.count) of \(entries.count) drawings")
    }

    private static func draw(_ selector: String, _ context: ChartTheme.Context, to folder: URL) throws -> Drawing {
        let appearance = try GalleryStyles.appearance(context)
        let clock = ContinuousClock()
        let start = clock.now
        let scene = try GallerySamples.scene(selector, appearance: appearance)
        let planning = clock.now - start
        let frame = scene.plan.sourceFrame.pointSize, size = CGSize(width: frame.width, height: frame.height)
        var pdf = Data()
        let pdfTime = try clock.measure { pdf = try ChartExport.pdf(scene, size: size) }
        let panels = scene.log.panels.sorted { $0.key < $1.key }.map { _, panel in
            var step = 1
            if case .thinned(let n) = panel.axisLabels { step = n }
            return PanelResult(deviation: panel.deviation, omittedLabels: panel.omittedLabels, shortenedNames: panel.shortenedNames,
                               labelStep: step, axisLabels: "\(panel.axisLabels)")
        }
        let picture = try ChartExport.image(scene, size: size)
        var image = Data()
        let imageTime = try clock.measure { image = try ChartExport.png(ChartExport.image(scene, size: size)) }
        try pdf.write(to: folder.appending(path: "\(context.rawValue).pdf"))
        try image.write(to: folder.appending(path: "\(context.rawValue).png"))
        if context == .standard {
            try Data(scene.plan.debugJSON().utf8).write(to: folder.appending(path: "plan.json"))
            let keyed = try GallerySamples.scene(selector, appearance: appearance, options: ChartOptions(redundancyKeys: true, finish: .plain))
            try ChartExport.png(ChartExport.image(keyed, size: size)).write(to: folder.appending(path: "keys.png"))
        }
        return Drawing(
            pdf: try PDFInspection(pdf), pdfBytes: pdf.count, pdfSHA256: hex(pdf), pngSHA256: hex(image), width: size.width, height: size.height,
            planMilliseconds: planning.milliseconds, pdfMilliseconds: pdfTime.milliseconds, imageMilliseconds: imageTime.milliseconds,
            panels: panels, edgePixels: try edgePixels(picture), redundancyKeys: scene.plan.legend.contains { $0.key != nil },
            audioGraph: AudioGraph(scene.plan) != nil, renderKey: try scene.renderKey(size: size, output: "pdf"))
    }

    private static func hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func edgePixels(_ image: CGImage) throws -> Int {
        let width = image.width, height = image.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw ChartExportError.missingContext }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { throw ChartExportError.missingContext }
        var count = 0
        for y in 0..<height {
            for x in 0..<width where x < 2 || y < 2 || x >= width - 2 || y >= height - 2 {
                let i = (y * width + x) * 4
                if (0..<3).contains(where: { abs(Int(bytes[i + $0]) - Int(bytes[$0])) > 2 }) { count += 1 }
            }
        }
        return count
    }
}

private extension Duration {
    var milliseconds: Double { Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15 }
}
#endif
