// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsSwiftUI
import CoreGraphics
import Foundation
import Testing

private struct Picture {
    var request: ChartRequest
    var size = CGSize(width: 480, height: 270)
    var format = ChartNumberFormat.german
}

private func columns(_ values: KeyValuePairs<String, Double>, _ selector: String = "keyed-measures/bar/vertical-category-column", table: JSONValue = true, annotations: JSONValue? = nil, valueBreak: JSONValue? = nil) -> ChartRequest {
    ChartRequest(selector: selector, data: .array(values.map { ["category": .string($0), "value": .number($1)] }),
                 context: ["unit": "Umsatz in Mio. Euro", "categoryOrder": .array(values.map { .string($0.key) })], annotations: annotations, valueBreak: valueBreak, dataTable: table)
}
private func parts(_ kind: String, _ categories: [String], _ segments: [String], _ values: [[Double]], table: JSONValue = ["total": true], annotations: JSONValue? = nil, valueBreak: JSONValue? = nil) -> ChartRequest {
    let data = zip(categories, values).flatMap { name, own in zip(segments, own).map { ["category": .string(name), "segment": .string($0), "value": .number($1)] as JSONValue } }
    return ChartRequest(selector: "keyed-measures/bar/\(kind)", data: .array(data), context: ["unit": "Umsatz in Mio. Euro", "categoryOrder": .array(categories.map { .string($0) }), "segmentOrder": .array(segments.map { .string($0) })],
                        annotations: annotations, valueBreak: valueBreak, dataTable: table)
}
private func arrow(_ from: String, _ to: String) -> JSONValue { [["kind": "change", "from": ["category": .string(from)], "to": ["category": .string(to)], "show": "percent"]] }

private func pictures() throws -> [(name: String, picture: Picture)] {
    let years = ["2021", "2022", "2023", "2024", "2025"], sales = [[38.1, 11.4, 6.2], [36.4, 14.8, 7.1], [35.2, 17.2, 8.4], [34.7, 21.5, 9.8], [33.8, 24.9, 12.3]], segments = ["Filialen", "Online", "Service"]
    let cities: KeyValuePairs = ["Hamburg": 48.2, "München": 41.7, "Köln": 29.3, "Leipzig": 18.6, "Freiburg": 9.4], ranked = "keyed-measures/bar/horizontal-ranked-bar"
    let further: JSONValue = [["name": "Filialen", "values": [14, 11, 9, 6, 3]], ["name": "zum Vorjahr", "values": ["+6,1 %", "+2,4 %", "\u{2212}3,8 %", "+11,2 %", "+0,9 %"]]]
    let states = ["Nordrhein-Westfalen", "Mecklenburg-Vorpommern", "Baden-Württemberg", "Schleswig-Holstein"]
    let offices: KeyValuePairs = ["Bundesministerium für Wohnen, Stadtentwicklung und Bauwesen": 1234.5, "Landesbetrieb Straßenbau Nordrhein-Westfalen, Regionalniederlassung Südwestfalen": 987.25,
                                  "Donaudampfschifffahrtsgesellschaft": 654, "Kurz": 12]
    let many: [JSONValue] = (0..<24).map { ["category": .string("\($0) Uhr"), "value": .number(Double($0) * 137.5)] }
    var out: [(String, Picture)] = [
        ("stack-total", Picture(request: parts("stacked-absolute-column", years, segments, sales))),
        ("stack", Picture(request: parts("stacked-absolute-column", years, segments, sales, table: true))),
        ("stack-arrow", Picture(request: parts("stacked-absolute-column", years, segments, sales, annotations: arrow("2021", "2025")))),
        ("stack-break", Picture(request: parts("stacked-absolute-column", ["2023", "2024", "2025"], segments, [[40, 30, 20], [2400, 28, 31], [70, 33, 40]], valueBreak: "auto"))),
        ("groups-break", Picture(request: parts("grouped-column", ["2023", "2024", "2025"], segments, [[40, 30, 20], [2400, 28, 31], [70, 33, 40]], table: true, valueBreak: "auto"))),
        ("long-names", Picture(request: parts("stacked-absolute-column", states, ["Öffentliche Verkehrsmittel und Fahrrad", "Motorisierter Individualverkehr", "Zu Fuß"], [[12345.5, 41200, 8], [2300, 3300, 7], [18900.25, 28000, 6], [99, 1200, 5]]), size: CGSize(width: 480, height: 300))),
        ("columns-further", Picture(request: columns(cities, table: ["columns": further, "total": true]))),
        ("bars-further", Picture(request: columns(cities, ranked, table: ["columns": further, "total": true]))),
        ("bars-arrow", Picture(request: columns(cities, ranked, table: ["columns": further], annotations: arrow("Hamburg", "Köln")))),
        ("negative", Picture(request: columns(["Jan": 12.5, "Feb": -8, "Mrz": 0, "Apr": -20.25, "Mai": 4], table: ["total": true]))),
        ("stack-line", Picture(request: parts("stacked-absolute-column", years, segments, sales, annotations: [["kind": "valueLine", "at": 80, "label": "Ziel"]]))),
        ("bars-line", Picture(request: columns(cities, ranked, annotations: [["kind": "valueLine", "at": "mean"]]))),
        ("bars-break", Picture(request: columns(["Nordrhein-Westfalen": 48000, "Bremen": 700, "Hessen": 400, "Saarland": 250], ranked, table: ["total": true], valueBreak: "auto"))),
        ("bars-long-names", Picture(request: columns(offices, ranked, table: ["total": true]), size: CGSize(width: 760, height: 460))),
        ("columns-long-names", Picture(request: columns(offices, table: ["total": true]), size: CGSize(width: 760, height: 460))),
        ("no-room", Picture(request: ChartRequest(selector: "keyed-measures/bar/vertical-category-column", data: .array(many), context: ["unit": "Besuche", "categoryOrder": .array((0..<24).map { .string("\($0) Uhr") })], dataTable: true))),
    ]
    for selector in DataTables.selectors.sorted() {
        let example = try ChartContract.contract(for: selector).example
        let request = ChartRequest(selector: selector, data: example.data, context: example.context, parameters: example.parameters, dataTable: true)
        // Its columns are as wide as their periods, and next to a quarter the months stand closer than their names on 540 pt.
        let width = selector == "indexed-series/bar/temporal-period-column" ? 680.0 : 540
        out.append(("all/" + selector.replacing("/", with: "--"), Picture(request: request, size: CGSize(width: width, height: 304), format: .posix)))
    }
    return out
}

/// Every table draws in both finishes and two themes, in a picture and in a PDF with its numbers, and the marks stay where they belong.
/// Set `CHART_DIFFS` to a folder to receive the pictures.
@MainActor @Test func tablesDraw() throws {
    for (name, picture) in try pictures() {
        let plan = try ChartPlan(picture.request, format: picture.format), table = try #require(plan.dataTable)
        for (look, appearance) in [("light", try GalleryStyles.appearance(.standard, profile: .rounded, scales: .rounded)), ("dark", try GalleryStyles.appearance(.midnight, profile: .rounded, scales: .rounded))] {
            for finish in [ChartFinish.refined, .plain] where finish == .refined || look == "light" {
                let scene = try ChartScene(plan: plan, appearance: appearance, options: ChartOptions(showsNotes: false, finish: finish))
                let text = try PDFInspection(ChartExport.pdf(scene, size: picture.size)).text
                #expect(scene.log.panels.values.allSatisfy { $0.deviation < 0.5 }, "\(name)")
                if let size = scene.log.sizeForTable {
                    #expect(name == "no-room" || finish == .plain, "\(name) needs \(size)")
                    #expect(size.width > picture.size.width || size.height > picture.size.height, "\(name)")
                } else {
                    #expect(name != "no-room")
                    for cell in table.lines.flatMap(\.cells) where !cell.isEmpty && !cell.contains(" ") && !cell.contains("\u{A0}") { #expect(text.contains(cell), "\(name) \(look): \(cell) in \(text)") }
                }
                guard let target = ProcessInfo.processInfo.environment["CHART_DIFFS"] else { continue }
                let folder = URL(fileURLWithPath: target).appending(path: "tables/\(name)")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try ChartExport.png(ChartExport.image(scene, size: picture.size, scale: 2)).write(to: folder.appending(path: "\(look)-\(finish == .plain ? "plain" : "refined").png"))
            }
        }
    }
}
