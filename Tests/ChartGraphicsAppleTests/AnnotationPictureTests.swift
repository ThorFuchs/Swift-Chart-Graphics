// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsSwiftUI
import CoreGraphics
import Foundation
import Testing

private func columns(_ values: KeyValuePairs<String, Double>, _ selector: String = "keyed-measures/bar/vertical-category-column", annotations: JSONValue? = nil, valueBreak: JSONValue? = nil) -> ChartRequest {
    ChartRequest(selector: selector, data: .array(values.map { ["category": .string($0), "value": .number($1)] }),
                 context: ["unit": "million euros", "categoryOrder": .array(values.map { .string($0.key) })], annotations: annotations, valueBreak: valueBreak)
}
private func arrow(_ from: JSONValue, _ to: JSONValue, _ show: String, _ form: String = "angled", _ position: String = "above") -> JSONValue {
    ["kind": "change", "from": from, "to": to, "show": .string(show), "form": .string(form), "position": .string(position)]
}
private func named(_ name: String) -> JSONValue { ["category": .string(name)] }

private let years: KeyValuePairs = ["2021": 100.0, "2022": 112, "2023": 131, "2024": 118, "2025": 156]
private let outlier: KeyValuePairs = ["North": 420.0, "South": 310, "West": 48000, "East": 560]
private let ranked = "keyed-measures/bar/horizontal-ranked-bar"

/// A waterfall whose steps are stacked from their parts. The level goes 100, 140, 120.
private func waterfallOfParts(annotations: JSONValue? = nil, valueBreak: JSONValue? = nil, dataTable: JSONValue? = nil) -> ChartRequest {
    ChartRequest(selector: "indexed-series/waterfall/waterfall-contributions",
                 data: [["step": "2024", "kind": "total", "part": "Shops", "value": 60], ["step": "2024", "kind": "total", "part": "Online", "value": 40],
                        ["step": "New", "kind": "change", "part": "Shops", "value": 25], ["step": "New", "kind": "change", "part": "Online", "value": 15],
                        ["step": "Lost", "kind": "change", "part": "Online", "value": -20], ["step": "2025", "kind": "total"]],
                 context: ["unit": "million euros"], annotations: annotations, valueBreak: valueBreak, dataTable: dataTable)
}

private func requests() -> KeyValuePairs<String, ChartRequest> {
    let several: JSONValue = [arrow(named("2021"), named("2025"), "annualGrowth"), arrow(named("2021"), named("2022"), "percent"), arrow(named("2024"), named("2025"), "both")]
    func one(_ form: String, _ position: String) -> JSONValue { [arrow(named("2021"), named("2025"), "annualGrowth", form, position)] }
    let segments: [JSONValue] = [("2023", [40.0, 30, 20]), ("2024", [2400, 28, 31]), ("2025", [70, 33, 40])].flatMap { name, own in
        zip(["Direct", "Partner", "Online"], own).map { ["category": .string(name), "segment": .string($0), "value": .number($1)] }
    }
    func parts(_ kind: String) -> ChartRequest {
        ChartRequest(selector: "keyed-measures/bar/\(kind)", data: .array(segments), context: ["unit": "million euros", "categoryOrder": ["2023", "2024", "2025"], "segmentOrder": ["Direct", "Partner", "Online"]],
                     annotations: [arrow(["category": "2023", "segment": "Partner"], ["category": "2025", "segment": "Partner"], "percent", "straight", kind == "grouped-column" ? "above" : "middle")], valueBreak: "auto")
    }
    return [
        "angled-above": columns(years, annotations: one("angled", "above")), "angled-middle": columns(years, annotations: one("angled", "middle")),
        "straight-above": columns(years, annotations: one("straight", "above")), "straight-middle": columns(years, annotations: one("straight", "middle")),
        "several": columns(years, annotations: several), "bars": columns(years, ranked, annotations: several),
        "waterfall": ChartRequest(selector: "indexed-series/waterfall/waterfall-contributions",
                                  data: [["step": "2024", "kind": "total", "value": 5100], ["step": "New", "kind": "change", "value": 105], ["step": "Lost", "kind": "change", "value": -80], ["step": "2025", "kind": "total"]],
                                  context: ["unit": "million euros"], annotations: [arrow(["step": "2024"], ["step": "2025"], "both")], valueBreak: ["from": 50, "to": 5000]),
        "line": ChartRequest(selector: "indexed-series/line/numeric-line", data: .array(zip(2018...2025, [40.0, 44, 39, 52, 61, 58, 70, 83]).map { ["x": .number(Double($0)), "y": .number($1)] }),
                             context: ["xUnit": "year", "yUnit": "million euros"], annotations: [arrow(["x": 2018], ["x": 2025], "annualGrowth", "straight")]),
        "break": columns(outlier, valueBreak: "auto"), "break-bars": columns(outlier, ranked, valueBreak: "auto"),
        "break-arrow": columns(outlier, annotations: [arrow(named("North"), named("West"), "absolute")], valueBreak: "auto"),
        "mean-target": columns(years, annotations: [["kind": "valueLine", "at": "mean"], ["kind": "valueLine", "at": 180, "label": "Target"]]),
        "mean-target-bars": columns(years, ranked, annotations: [["kind": "valueLine", "at": "mean"], ["kind": "valueLine", "at": 170, "label": "Target"]]),
        "target-arrow": columns(years, annotations: [["kind": "valueLine", "at": 180, "label": "Target"], arrow(named("2021"), named("2025"), "annualGrowth")]),
        "waterfall-parts": waterfallOfParts(), "waterfall-parts-table": waterfallOfParts(dataTable: true),
        "waterfall-parts-arrow": waterfallOfParts(annotations: [arrow(["step": "2024"], ["step": "2025"], "both")], valueBreak: ["from": 5, "to": 55]),
        "stack": parts("stacked-absolute-column"), "groups": parts("grouped-column"),
    ]
}

/// Every arrow, every line at a value and every break draws in both finishes and two themes, in a picture and in a PDF with its numbers.
/// Set `CHART_DIFFS` to a folder to receive the pictures.
@MainActor @Test func arrowsAndBreaksDraw() throws {
    let size = CGSize(width: 480, height: 300)
    for (name, request) in requests() {
        let plan = try ChartPlan(request)
        for (look, appearance) in [("light", try GalleryStyles.appearance(.standard)), ("dark", try GalleryStyles.appearance(.midnight, profile: .rounded))] {
            for finish in [ChartFinish.refined, .plain] {
                let scene = try ChartScene(plan: plan, appearance: appearance, options: ChartOptions(finish: finish))
                let text = try PDFInspection(ChartExport.pdf(scene, size: size)).text
                for change in plan.panels[0].changes ?? [] {
                    // The text of a PDF can lose the sign, which some faces take from another font.
                    let number = String((change.text.split { $0 == " " || $0 == "\u{A0}" }.first ?? "").drop { !$0.isNumber })
                    #expect(text.contains(number), "\(name) \(look): \(number) in \(text)")
                }
                if name.hasPrefix("mean-target") { #expect(text.contains("123.4") && text.contains("Target"), "\(name) \(look): \(text)") }
                if name.hasPrefix("waterfall-parts") { #expect(["Shops", "Online", "120"].allSatisfy(text.contains), "\(name) \(look): \(text)") }
                if name == "waterfall-parts" { #expect(["25", "15", "40"].allSatisfy(text.contains) && scene.log.panels.values.allSatisfy(\.omittedLabels.isEmpty), "\(name) \(look): \(scene.log.panels)") }
                if plan.panels[0].valueBreak != nil, name.hasPrefix("break") { #expect(text.contains("48,000"), "\(name) \(look): \(text)") }
                #expect(scene.log.panels.values.allSatisfy { $0.deviation < 0.5 }, "\(name)")
                guard let target = ProcessInfo.processInfo.environment["CHART_DIFFS"] else { continue }
                let folder = URL(fileURLWithPath: target).appending(path: "annotations/\(name)")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try ChartExport.png(ChartExport.image(scene, size: size, scale: 2)).write(to: folder.appending(path: "\(look)-\(finish == .plain ? "plain" : "refined").png"))
            }
        }
    }
}
