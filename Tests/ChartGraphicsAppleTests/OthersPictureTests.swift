// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsSwiftUI
import CoreGraphics
import Foundation
import Testing

private let rest: [(String, Double)] = [("Österreich", 64), ("Schweiz", 58), ("Belgien", 41), ("Tschechien", 33), ("Dänemark", 27), ("Portugal", 22), ("Vereinigtes Königreich", 19.5), ("Irland", 11), ("Ungarn", 9), ("Griechenland", 6.5), ("Malta", 2)]
private let largest: [(String, Double)] = [("Deutschland", 412), ("Frankreich", 298), ("Niederlande", 187), ("Italien", 143), ("Polen", 96)]

private func others(_ role: String, _ entries: [(String, Double)] = rest) -> JSONValue {
    ["role": .string(role), "label": "Sonstige", "note": ["more": "und {count} weitere"], "entries": .array(entries.map { ["name": .string($0.0), "value": .number($0.1)] })]
}
private func one(_ selector: String, _ entries: [(String, Double)] = rest, table: JSONValue? = nil) -> ChartRequest {
    let all = largest + [("Sonstige", entries.reduce(0) { $0 + $1.1 })]
    var context: [String: JSONValue] = ["unit": "Umsatz in Mio. Euro"]
    if ["vertical-category-column", "horizontal-ranked-bar", "category-dot"].contains(where: selector.hasSuffix) { context["categoryOrder"] = .array(all.map { .string($0.0) }) }
    return ChartRequest(selector: selector, data: .array(all.map { ["category": .string($0.0), "value": .number($0.1)] }), context: .object(context), dataTable: table, others: others("category", entries))
}
private func parts(_ selector: String, _ role: String, _ other: String, _ places: [JSONValue], context: [String: JSONValue]) -> ChartRequest {
    let names = ["Filialen", "Online", "Service", "Sonstige"]
    let data = names.enumerated().flatMap { i, name in places.enumerated().map { j, place in [role: .string(name), other: place, "value": .number(Double(40 - 9 * i + 3 * j))] as JSONValue } }
    return ChartRequest(selector: selector, data: .array(data), context: .object(context.merging(["unit": "Umsatz in Mio. Euro"]) { first, _ in first }), others: others(role))
}

private func pictures() -> [(name: String, request: ChartRequest)] {
    let years: [JSONValue] = ["2023", "2024", "2025"], names: JSONValue = ["Filialen", "Online", "Service", "Sonstige"]
    return [
        ("ring", one("keyed-measures/composition/radial-part-to-whole")),
        ("columns", one("keyed-measures/bar/vertical-category-column")),
        ("ranked", one("keyed-measures/bar/horizontal-ranked-bar")),
        ("ranked-table", one("keyed-measures/bar/horizontal-ranked-bar", table: ["total": true])),
        ("pareto", one("keyed-measures/bar/pareto-column")),
        ("lollipop", one("keyed-measures/dot/lollipop-comparison")),
        ("dots", one("keyed-measures/dot/category-dot")),
        ("long", one("keyed-measures/bar/horizontal-ranked-bar", (1...60).map { ("Gemeinde \($0)", Double(61 - $0)) })),
        ("stack", parts("keyed-measures/bar/stacked-absolute-column", "segment", "category", years, context: ["categoryOrder": .array(years), "segmentOrder": names])),
        ("shares", parts("keyed-measures/bar/horizontal-stacked-proportion", "component", "category", years, context: [:])),
        ("fields", parts("keyed-measures/marimekko/marimekko", "component", "group", years, context: [:])),
        ("areas", parts("indexed-series/area/stacked-absolute-area", "series", "x", [2021, 2022, 2023, 2024], context: [:])),
        ("stream", parts("indexed-series/area/streamgraph", "series", "x", [2021, 2022, 2023, 2024], context: ["seriesOrder": names, "xUnit": "Jahr"])),
    ]
}

/// The note stands below the drawing in both finishes and two themes, with every entry or the sum of the rest.
/// Set `CHART_DIFFS` to a folder to receive the pictures.
@MainActor @Test func notesOnGatheredMembersDraw() throws {
    let size = CGSize(width: 480, height: 300)
    for (name, request) in pictures() {
        let plan = try ChartPlan(request, format: .german)
        for (look, appearance) in [("light", try GalleryStyles.appearance(.standard, profile: .rounded, scales: .rounded)), ("dark", try GalleryStyles.appearance(.midnight, profile: .rounded, scales: .rounded))] {
            for finish in [ChartFinish.refined, .plain] where finish == .refined || look == "light" {
                let scene = try ChartScene(plan: plan, appearance: appearance, options: ChartOptions(showsNotes: false, finish: finish))
                // A PDF breaks its text where the lines do.
                let text = try PDFInspection(ChartExport.pdf(scene, size: size)).text.filter { !$0.isWhitespace }
                #expect(text.contains(name == "long" ? "Gemeinde160,Gemeinde259" : "Österreich64,Schweiz58"), "\(name) \(look): \(text)")
                #expect(text.contains(name == "long" ? "weitere(" : "Malta2"), "\(name) \(look): \(text)")
                #expect(scene.log.panels.values.allSatisfy { $0.deviation < 0.5 }, "\(name)")
                guard let target = ProcessInfo.processInfo.environment["CHART_DIFFS"] else { continue }
                let folder = URL(fileURLWithPath: target).appending(path: "others/\(name)")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try ChartExport.png(ChartExport.image(scene, size: size, scale: 2)).write(to: folder.appending(path: "\(look)-\(finish == .plain ? "plain" : "refined").png"))
            }
        }
    }
}
