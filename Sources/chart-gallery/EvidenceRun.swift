// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import Foundation

/// Draws every contract example and writes down what came out.
@MainActor
enum EvidenceRun {
    struct Entry: Codable {
        var selector: String
        var pdf: PDFInspection
        var pdfBytes: Int
        var planMilliseconds: Double
        var pdfMilliseconds: Double
        var imageMilliseconds: Double
        var deviation: Double
        var omittedLabels: [String]
        var shortenedNames: [String]
        var axisLabels: [String]
        /// The legend has letters for readers who cannot tell the colours apart, so `keys.png` differs from `standard.png`.
        var redundancyKeys: Bool
        var items: Int
        var diagnostics: [ChartDiagnostic]
        var audioGraph: Bool
        var renderKey: String
    }
    struct Report: Codable {
        var system: String
        var styleRevision: String
        var rendererVersion: String
        var faces: [String]
        var peakMemoryBytes: Int
        var entries: [Entry]
    }

    static func render(to root: URL) throws {
        let files = FileManager.default
        var entries: [Entry] = []
        for profile in try ChartProfile.catalog() {
            let folder = root.appending(path: profile.id, directoryHint: .isDirectory)
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            for context in [ChartTheme.Context.standard, .midnight] {
                let appearance = try GalleryStyles.appearance(context)
                let clock = ContinuousClock()
                var scene: ChartScene?
                let planning = try clock.measure { scene = try GallerySamples.scene(profile.id, appearance: appearance) }
                guard let scene else { continue }
                let frame = scene.plan.sourceFrame.pointSize, size = CGSize(width: frame.width, height: frame.height)
                var pdf = Data()
                let pdfTime = try clock.measure { pdf = try ChartExport.pdf(scene, size: size) }
                var image = Data()
                let imageTime = try clock.measure { image = try ChartExport.png(ChartExport.image(scene, size: size)) }
                try pdf.write(to: folder.appending(path: "\(context.rawValue).pdf"))
                try image.write(to: folder.appending(path: "\(context.rawValue).png"))
                guard context == .standard else { continue }
                let reports = scene.log.panels.sorted { $0.key < $1.key }.map(\.value)
                entries.append(Entry(
                    selector: profile.id, pdf: try PDFInspection(pdf), pdfBytes: pdf.count,
                    planMilliseconds: planning.milliseconds, pdfMilliseconds: pdfTime.milliseconds, imageMilliseconds: imageTime.milliseconds,
                    deviation: reports.map(\.deviation).max() ?? 0, omittedLabels: reports.flatMap(\.omittedLabels),
                    shortenedNames: reports.flatMap(\.shortenedNames), axisLabels: reports.map { "\($0.axisLabels)" },
                    redundancyKeys: scene.plan.legend.contains { $0.key != nil }, items: scene.plan.items.count, diagnostics: scene.plan.diagnostics,
                    audioGraph: AudioGraph(scene.plan) != nil, renderKey: try scene.renderKey(size: size, output: "pdf")))
            }
            let keyed = try GallerySamples.scene(profile.id, appearance: GalleryStyles.appearance(.standard), options: ChartOptions(redundancyKeys: true))
            let frame = keyed.plan.sourceFrame.pointSize
            try ChartExport.png(ChartExport.image(keyed, size: CGSize(width: frame.width, height: frame.height))).write(to: folder.appending(path: "keys.png"))
        }
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let faces = try GalleryStyles.appearance(.standard).runs.map { "\($0.role) \($0.face.postScriptName) \($0.face.sha256) \($0.sizePoints) pt" }
        let report = Report(system: ProcessInfo.processInfo.operatingSystemVersionString, styleRevision: ChartTheme.styleRevision,
                            rendererVersion: ChartScene.rendererVersion, faces: faces, peakMemoryBytes: Int(usage.ru_maxrss), entries: entries)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(report).write(to: root.appending(path: "report.json"))
        print("\(entries.count) profiles drawn")
    }
}

private extension Duration {
    var milliseconds: Double { Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15 }
}
#endif
