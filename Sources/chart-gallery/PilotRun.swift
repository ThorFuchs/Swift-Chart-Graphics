// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import Charts
import CoreGraphics
import Foundation
import SwiftUI

/// Draws every request in a folder and the example of its contract twice: as the plan is, and with the refined finish.
@MainActor
enum PilotRun {
    static func render(_ requests: URL, to root: URL) throws {
        var lines: [String] = [], known: Set<String> = []
        let files = try FileManager.default.contentsOfDirectory(at: requests, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for file in files {
            let name = file.deletingPathExtension().lastPathComponent, request = try ChartRequest(json: Data(contentsOf: file))
            if known.insert(request.selector).inserted, let type = name.components(separatedBy: "--").first {
                let example = try ChartContract.contract(for: request.selector).example
                draw(ChartRequest(selector: request.selector, data: example.data, context: example.context, parameters: example.parameters), "\(type)--normal", root, &lines)
            }
            draw(request, name, root, &lines)
        }
        // Every other profile, for the review group by group.
        let all = root.appending(path: "all", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: all, withIntermediateDirectories: true)
        for profile in try ChartProfile.catalog() where !known.contains(profile.id) {
            do {
                let example = try ChartContract.contract(for: profile.id).example
                draw(ChartRequest(selector: profile.id, data: example.data, context: example.context, parameters: example.parameters), profile.id.replacingOccurrences(of: "/", with: "--"), all, &lines)
            } catch { lines.append("\(profile.id): \(error)") }
        }
        // Two choices that stay open: marks that differ without colour, and a drawing that says its title and notes itself.
        for context in [ChartTheme.Context.standard, .midnight] {
            for (selector, name, options) in [
                ("indexed-series/line/numeric-multiseries-line", "variant-line-dashed", ChartOptions(redundancyKeys: true, showsNotes: false, finish: .refined)),
                ("sample-populations/box/grouped-sample-boxplot", "variant-title-and-notes", ChartOptions(title: "Delivery times by service", finish: .refined)),
            ] {
                let example = try ChartContract.contract(for: selector).example
                let request = ChartRequest(selector: selector, data: example.data, context: example.context, parameters: example.parameters)
                let scene = try ChartScene(plan: ChartPlan(request), appearance: GalleryStyles.appearance(context, profile: .rounded, scales: .rounded), options: options)
                try ChartExport.png(ChartExport.image(scene, size: CGSize(width: 640, height: 400), scale: 2)).write(to: root.appending(path: "\(name).\(context.rawValue).png"))
            }
        }
        try ChartExport.png(probe()).write(to: root.appending(path: "swift-charts.png"))
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: root.appending(path: "report.txt"))
        print("\(files.count) requests")
    }

    private static func draw(_ request: ChartRequest, _ name: String, _ root: URL, _ lines: inout [String]) {
        for context in [ChartTheme.Context.standard, .midnight] {
            for (kind, options) in [("today", ChartOptions()), ("new", ChartOptions(showsNotes: false, finish: .refined))] {
                do {
                    let scene = try ChartScene(plan: ChartPlan(request), appearance: GalleryStyles.appearance(context, profile: .rounded, scales: kind == "new" ? .rounded : .v1), options: options, assets: ChartPictures.images(in: request))
                    let image = try ChartExport.image(scene, size: CGSize(width: 640, height: 400), scale: 2)
                    try ChartExport.png(image).write(to: root.appending(path: "\(name).\(kind).\(context.rawValue).png"))
                    let omitted = scene.log.panels.values.flatMap(\.omittedLabels).sorted(), worst = scene.log.panels.values.map(\.deviation).max() ?? 0
                    if !omitted.isEmpty || worst > 0.1 { lines.append("\(name) \(kind) \(context.rawValue): left out \(omitted), deviation \(worst)") }
                } catch { lines.append("\(name) \(kind) \(context.rawValue): \(error)") }
            }
        }
    }

    /// Bars as Swift Charts draws them without any choice of ours, to see which corners it rounds.
    private static func probe() throws -> CGImage {
        let values = [("A", 5.0), ("B", 3.0), ("C", -2.0)]
        let view = HStack(spacing: 24) {
            Chart(values, id: \.0) { BarMark(x: .value("x", $0.0), y: .value("y", $0.1)) }
            Chart(values, id: \.0) { BarMark(x: .value("x", $0.1), y: .value("y", $0.0)) }
            Chart([("A", "p", 3.0), ("A", "q", 2.0), ("B", "p", 1.0), ("B", "q", 3.0)], id: \.1) { BarMark(x: .value("x", $0.0), y: .value("y", $0.2)).foregroundStyle(by: .value("s", $0.1)) }
            Chart(values, id: \.0) { BarMark(x: .value("x", $0.0), y: .value("y", $0.1)).cornerRadius(8) }
        }
        .padding(16).background(.white).frame(width: 900, height: 260)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 4
        guard let image = renderer.cgImage else { throw ChartExportError.noPage }
        return image
    }
}
#endif
