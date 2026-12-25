// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import CoreGraphics
import Foundation

/// Draws the example of every contract in the rounded look and in a style of its own, for looking at them. The evidence uses `EvidenceRun`.
@MainActor
enum ExampleRun {
    /// Loud colours and a monospaced font, so that whatever keeps the look of the profile stands out.
    private static func ownStyle(_ context: ChartTheme.Context) throws -> ChartAppearance {
        func color(_ hex: UInt32) -> ChartRGB {
            ChartRGB(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
        }
        let style = context == .midnight
            ? ChartStyle(background: color(0x10241A), label: color(0xE0FFE0), accent: color(0xFFAB40), palette: [0xFFAB40, 0x80DEEA, 0xF48FB1].map(color), fontFamily: "Cascadia Mono")
            : ChartStyle(background: color(0xFFF4D6), label: color(0x3B0A45), stroke: color(0xA0522D), accent: color(0xC2185B), palette: [0xC2185B, 0x00796B, 0x5D4037, 0xF57C00].map(color), fontFamily: "Cascadia Mono")
        return try ChartAppearance(theme: ChartTheme(profile: .rounded, context: context).styled(style))
    }

    /// The colours of the profile with a gradient and patterns.
    private static func filledStyle(_ context: ChartTheme.Context) throws -> ChartAppearance {
        let theme = try ChartTheme(profile: .rounded, context: context)
        let first = try theme.categorical(count: 1)[0], light = ChartRGB(red: (1 + first.red) / 2, green: (1 + first.green) / 2, blue: (1 + first.blue) / 2)
        var style = ChartStyle()
        style.fills = [.gradient(angle: 90, stops: [.init(offset: 0, color: light), .init(offset: 1, color: first)])]
            + ["stripes.diagonal", "dots.fine", "grids.crosses", "checks.diamonds", "curves.wave", "masonry.brick", "tessellation.hexagon"].map { .pattern($0) }
        return try ChartAppearance(theme: theme.styled(style))
    }

    static func render(to root: URL) throws {
        var lines: [String] = [], failed = 0
        let profiles = try ChartProfile.catalog()
        let looks = try [
            ("standard", GalleryStyles.appearance(.standard, profile: .rounded)), ("midnight", GalleryStyles.appearance(.midnight, profile: .rounded)),
            ("own-light", ownStyle(.standard)), ("own-dark", ownStyle(.midnight)),
            ("filled-light", filledStyle(.standard)), ("filled-dark", filledStyle(.midnight)),
        ]
        for profile in profiles {
            let folder = root.appending(path: profile.id, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (name, appearance) in looks {
                do {
                    let scene = try GallerySamples.contractScene(profile.id, appearance: appearance)
                    let image = try ChartExport.image(scene, size: CGSize(width: 640, height: 400), scale: 2)
                    try ChartExport.png(image).write(to: folder.appending(path: "\(name).png"))
                    // Another code draws patterns in a PDF.
                    if name.hasPrefix("filled") { try ChartExport.pdf(scene, size: CGSize(width: 640, height: 400)).write(to: folder.appending(path: "\(name).pdf")) }
                    guard name == "standard" else { continue }
                    let omitted = scene.log.panels.values.flatMap(\.omittedLabels).sorted(), shortened = scene.log.panels.values.flatMap(\.shortenedNames).sorted()
                    if !omitted.isEmpty { lines.append("\(profile.id): left out \(omitted.joined(separator: ", "))") }
                    if !shortened.isEmpty { lines.append("\(profile.id): shortened \(shortened.joined(separator: ", "))") }
                    lines += scene.plan.diagnostics.map { "\(profile.id): \($0.kind.rawValue), \($0.message)" }
                } catch {
                    failed += 1
                    lines.append("\(profile.id) \(name): \(error)")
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
        let count = profiles.count * looks.count + GallerySamples.forms.count * 2
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: root.appending(path: "report.txt"))
        print("\(count - failed) of \(count) drawings")
        if failed > 0 { throw ChartExportError.noPage }
    }
}
#endif
