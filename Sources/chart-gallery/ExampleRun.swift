// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import CoreGraphics
import Foundation

/// Draws the example of every contract in the rounded look, for looking at them. The evidence uses `EvidenceRun`.
@MainActor
enum ExampleRun {
    static func render(to root: URL) throws {
        var lines: [String] = [], failed = 0
        let profiles = try ChartProfile.catalog()
        for profile in profiles {
            let folder = root.appending(path: profile.id, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for context in [ChartTheme.Context.standard, .midnight] {
                do {
                    let scene = try GallerySamples.contractScene(profile.id, appearance: GalleryStyles.appearance(context, profile: .rounded))
                    let image = try ChartExport.image(scene, size: CGSize(width: 640, height: 400), scale: 2)
                    try ChartExport.png(image).write(to: folder.appending(path: "\(context.rawValue).png"))
                    guard context == .standard else { continue }
                    let omitted = scene.log.panels.values.flatMap(\.omittedLabels).sorted(), shortened = scene.log.panels.values.flatMap(\.shortenedNames).sorted()
                    if !omitted.isEmpty { lines.append("\(profile.id): left out \(omitted.joined(separator: ", "))") }
                    if !shortened.isEmpty { lines.append("\(profile.id): shortened \(shortened.joined(separator: ", "))") }
                    lines += scene.plan.diagnostics.map { "\(profile.id): \($0.kind.rawValue), \($0.message)" }
                } catch {
                    failed += 1
                    lines.append("\(profile.id) \(context.rawValue): \(error)")
                }
            }
        }
        for (index, form) in GallerySamples.forms.enumerated() {
            for context in [ChartTheme.Context.standard, .midnight] {
                do {
                    let scene = try ChartScene(plan: ChartPlan(GallerySamples.form(index)), appearance: GalleryStyles.appearance(context, profile: .rounded))
                    let image = try ChartExport.image(scene, size: CGSize(width: 640, height: 400), scale: 2)
                    try ChartExport.png(image).write(to: root.appending(path: "\(form.selector)/\(form.parameter)-\(context.rawValue).png"))
                } catch {
                    failed += 1
                    lines.append("\(form.selector) \(form.parameter) \(context.rawValue): \(error)")
                }
            }
        }
        let count = (profiles.count + GallerySamples.forms.count) * 2
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: root.appending(path: "report.txt"))
        print("\(count - failed) of \(count) drawings")
        if failed > 0 { throw ChartExportError.noPage }
    }
}
#endif
