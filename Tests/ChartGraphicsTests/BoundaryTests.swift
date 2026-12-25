// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
import Foundation
import Testing

private func code(_ body: () throws -> Void) -> ChartIssue.Code? {
    do { try body(); return nil } catch { return (error as? ChartIssue)?.code }
}

@Test func requestDecodingIsBounded() throws {
    let good = #"{"selector":"keyed-measures/bar/vertical-category-column","data":[],"context":{}}"#
    #expect(try ChartRequest(json: Data(good.utf8)).parameters == [:])
    for (bad, expected) in [
        ("[1]", ChartIssue.Code.malformed), ("{", .malformed), (#"{"selector":"a"}"#, .malformed),
        (good.replacingOccurrences(of: "\"data\"", with: "\"rows\""), .malformed),
        ("\u{FEFF}{}x", .malformed),
    ] { #expect(code { _ = try ChartRequest(json: Data(bad.utf8)) } == expected, "\(bad)") }
    let deep = String(repeating: "[", count: 100) + String(repeating: "]", count: 100)
    #expect(code { _ = try JSONValue(parsing: Data(deep.utf8)) } == .limit)
    #expect(code { _ = try JSONValue(parsing: Data(good.utf8), limits: .init(bytes: 10)) } == .limit)
    #expect(code { _ = try JSONValue(parsing: Data("[1,2,3,4]".utf8), limits: .init(values: 3)) } == .limit)
}

@Test func selectorsAreComplete() throws {
    for name in ["vertical-category-column", "point-interval-estimate", "bar/vertical-category-column", ""] {
        #expect(code { _ = try ChartPlan(ChartRequest(selector: name, data: [], context: [:])) } == .unknownSelector)
    }
}

@Test func nonFiniteNumbersAreRejected() throws {
    for bad in [Double.nan, .infinity, -.infinity] {
        var request = try ChartRequest.example("multivariate-observations/scatter/xy-scatter")
        request.data = [["x": .number(bad), "y": 1], ["x": 1, "y": 2]]
        #expect(code { _ = try ChartPlan(request) } == .schema)
    }
}

@Test func issuesNameTheRow() throws {
    var request = try ChartRequest.example("keyed-measures/bar/vertical-category-column")
    let rows = try #require(request.data.arrayValue)
    request.data = .array(rows + [rows[1]])
    do {
        _ = try ChartPlan(request)
        Issue.record("a repeated category was accepted")
    } catch let issue as ChartIssue {
        #expect(issue.code == .duplicate)
        #expect(issue.row == rows.count)
        #expect(issue.path == "/data/\(rows.count)/category")
        #expect(issue.identity == rows[1]["category"]?.stringValue)
    }
}

@Test func rowsAreLimited() throws {
    var request = try ChartRequest.example("multivariate-observations/scatter/xy-scatter")
    request.data = .array((0..<10_001).map { ["x": .number(Double($0)), "y": 1] })
    #expect(code { _ = try ChartPlan(request) } == .limit)
    request.data = .array((0..<10_000).map { ["x": .number(Double($0)), "y": 1] })
    #expect(try ChartPlan(request).items.count == 10_000)
}

@Test func missingIsNotZero() throws {
    var request = try ChartRequest.example("indexed-series/line/numeric-line")
    request.data = [["x": 0, "y": 1], ["x": 1, "y": 2], ["x": 2, "y": .null], ["x": 3, "y": 4], ["x": 4, "y": 5]]
    let plan = try ChartPlan(request)
    let lines = plan.panels[0].layers.flatMap { layer -> [Layer.Line] in if case .lines(let l) = layer { l } else { [] } }
    #expect(lines.map(\.points.count) == [2, 2])
    #expect(plan.diagnostics.contains { $0.kind == .missing })
    #expect(plan.table.rows[2][1] == "")
}

@Test func numberTextFollowsTheRequestOnly() throws {
    let german = ChartNumberFormat.german
    #expect(german.string(1234567.5) == "1.234.567,5")
    #expect(german.string(-0.25) == "\u{2212}0,25")
    #expect(ChartNumberFormat.posix.string(1234) == "1234")
    #expect(ChartNumberFormat.posix.string(0.1 + 0.2) == "0.3")
    let request = try ChartRequest.example("sample-populations/histogram/empirical-cdf")
    let plan = try ChartPlan(request, format: .german)
    #expect(plan.panels[0].y.ticks.contains { $0.label.contains(",") } || plan.panels[0].y.ticks.contains { $0.label.contains("%") })
}

@Test func numbersKeepTheirDigits() {
    let format = ChartNumberFormat.posix
    // Supplied values, also those that six digits cannot tell apart.
    for (value, text) in [(12345.67, "12345.67"), (123456.78, "123456.78"), (100.0001, "100.0001"), (100.0002, "100.0002"), (0.1234567890123456, "0.1234567890123456"),
                          (1234567890, "1.23456789e9"), (1234567891, "1.234567891e9"), (999_999_999, "999999999"), (1e9, "1e9"), (0.0001, "0.0001"), (0.00001234, "1.234e-5"),
                          (-1500, "\u{2212}1500"), (5e-324, "5e-324"), (1e300, "1e300")] {
        #expect(format.exact(value) == text)
    }
    // Results of a calculation. A number that ends is kept, one that does not is cut.
    for (value, text) in [(0.1 + 0.2, "0.3"), (100000.5 + 23456.28, "123456.78"), (1.0 / 3, "0.333333"), (1_000_000.0 / 3, "333333.33"), (20_000_000_000.0 / 3, "6.66666666667e9")] {
        #expect(format.string(value) == text)
    }
    for (low, high) in [(1_000_000.2, 1_000_000.6), (1e12, 1e12 + 0.01), (-0.30000001, -0.3), (1e-20, 7e-20)] {
        let labels = Ticks.nice(low, high, format: format).ticks.map(\.label)
        #expect(labels.count > 2 && Set(labels).count == labels.count, "\(labels)")
    }
}

/// Every example again with its numbers far from zero and with more digits. Whatever a profile accepts, it repeats exactly in the table,
/// and no axis shows one number twice.
@Test func movedExamplesKeepTheirDigits() throws {
    var accepted = 0
    for profile in try ChartProfile.catalog() {
        for shift in [1_000_000.25, 0.00012345] {
            var request = try ChartRequest.example(profile.id)
            guard let rows = request.data.arrayValue else { continue }
            request.data = .array(rows.map { row in
                .object((row.objectValue ?? [:]).mapValues { value in value.numberValue.map { .number($0 + shift) } ?? value })
            })
            guard let plan = try? ChartPlan(request) else { continue }
            accepted += 1
            for (row, cells) in zip(request.data.arrayValue ?? [], plan.table.rows) {
                for (column, cell) in zip(plan.table.columns, cells) {
                    guard let value = row.objectValue?[column]?.numberValue else { continue }
                    #expect(Double(cell.replacingOccurrences(of: "\u{2212}", with: "-")) == value, "\(profile.id) \(column): \(cell)")
                }
            }
            for panel in plan.panels {
                for axis in [panel.x, panel.y] where !axis.hidden {
                    // A pyramid counts away from zero on both sides.
                    let mirrored = profile.id == "keyed-measures/bar/population-pyramid"
                    let places = Set(axis.ticks.map { mirrored ? abs($0.value) : $0.value })
                    #expect(Set(axis.ticks.map(\.label)).count == places.count, "\(profile.id): \(axis.ticks.map(\.label))")
                }
            }
        }
    }
    #expect(accepted > 100, "\(accepted)")
    var request = try ChartRequest.example("keyed-measures/bar/vertical-category-column")
    request.data = .array([["category": "Research", "value": 123456.78], ["category": "Design", "value": 1234567891], ["category": "Delivery", "value": 0.1234567890123456]])
    #expect(try ChartPlan(request).items.map(\.value) == ["value 123456.78", "value 1.234567891e9", "value 0.1234567890123456"])
}

@Test func transformRunsBothWays() throws {
    for profile in try ChartProfile.catalog() {
        let plan = try ChartPlan(.example(profile.id))
        for (index, panel) in plan.panels.enumerated() {
            let t = PlotTransform(panel: panel, frame: PlanRect(x: 31, y: 7, width: 400, height: 220))
            for item in plan.items where item.panel == index {
                let p = try #require(t.point(item.x, item.y), "\(profile.id) \(item.label)")
                #expect(t.frame.grown(0.001).contains(PlanRect(x: p.x, y: p.y, width: 0, height: 0)), "\(profile.id) \(item.label)")
                let back = try #require(t.values(at: PlanPoint(min(max(p.x, 31), 431), min(max(p.y, 7), 227))))
                func same(_ a: PlanValue, _ b: PlanValue, _ scale: Axis.Scale) -> Bool {
                    if case .number(let u) = a, case .number(let v) = b, case .number(let low, let high) = scale { return abs(u - v) <= 1e-6 * (high - low) }
                    return a == b
                }
                #expect(same(back.x, item.x, panel.x.scale) && same(back.y, item.y, panel.y.scale), "\(profile.id) \(item.label)")
            }
        }
    }
}

@Test func labelsNeverOverlap() throws {
    let request = try ChartRequest.example("multivariate-observations/scatter/xy-scatter")
    let panel = try ChartPlan(request).panels[0]
    guard case .number(let a, let b) = panel.x.scale, case .number(let c, let d) = panel.y.scale else { return }
    let t = PlotTransform(panel: panel, frame: PlanRect(x: 0, y: 0, width: 200, height: 100))
    let labels = (0..<8).map { _ in Layer.Label(text: "same place", x: .number((a + b) / 2), y: .number((c + d) / 2), anchor: .above, distance: 4) }
    let result = LabelLayout.place(labels, in: t, bounds: t.frame) { _ in (40, 15) }
    #expect(result.placed.count == 2)
    #expect(result.omitted.count == 6)
    for (i, one) in result.placed.enumerated() {
        for other in result.placed.dropFirst(i + 1) { #expect(!one.frame.grown(-1).intersects(other.frame.grown(-1))) }
    }
}

/// The label of a layout stands on the side where no line runs through it, or on its own side if there is no such side.
@Test func labelsAvoidLines() throws {
    let scale = Axis.Scale.number(lower: 0, upper: 100)
    func side(_ lines: [LabelLayout.Segment], movable: Bool = true) throws -> PlanRect {
        var panel = try ChartPlan(.example("multivariate-observations/scatter/xy-scatter")).panels[0]
        (panel.x.scale, panel.y.scale) = (scale, scale)
        let t = PlotTransform(panel: panel, frame: PlanRect(x: 0, y: 0, width: 100, height: 100))
        let label = Layer.Label(text: "Market", x: .number(50), y: .number(50), anchor: .above, distance: 5, movable: movable)
        return try #require(LabelLayout.place([label], in: t, bounds: t.frame, lines: lines) { _ in (30, 12) }.placed.first).frame
    }
    let up = LabelLayout.Segment(PlanPoint(50, 50), PlanPoint(50, 0)), down = LabelLayout.Segment(PlanPoint(50, 50), PlanPoint(50, 100))
    #expect(try side([]).maxY == 45)
    #expect(try side([up]).y == 55)
    #expect(try side([up, down]).x == 55)
    #expect(try side([up], movable: false).maxY == 45)
}

/// The second event of a year stands above the first one, so its line would cross the name of the first.
@Test func examplesKeepLinesOffTheirNames() throws {
    let selectors = ["indexed-series/timeline/ordered-event-timeline", "indexed-series/rank-change/rank-bump-series", "indexed-series/rank-change/slope-comparison"]
    for selector in selectors {
        let example = try ChartContract.contract(for: selector).example
        let panel = try ChartPlan(ChartRequest(selector: selector, data: example.data, context: example.context, parameters: example.parameters)).panels[0]
        let t = PlotTransform(panel: panel, frame: PlanRect(x: 0, y: 0, width: 590, height: 310)), lines = LabelLayout.lines(of: panel, in: t)
        let labels = panel.layers.flatMap { layer -> [Layer.Label] in if case .labels(let labels) = layer { labels } else { [] } }
        let result = LabelLayout.place(labels, in: t, bounds: t.frame.grown(2), lines: lines) { (Double($0.text.count) * 6.6, 15) }
        #expect(!lines.isEmpty && result.omitted.isEmpty, "\(selector)")
        for one in result.placed { #expect(lines.allSatisfy { $0.length(in: one.frame.grown(-2)) < 1 }, "\(selector) \(one.label.text)") }
    }
}

/// The rings of four levels are narrow, but short names still fit into them.
@Test func deepSunburstNamesItsParts() throws {
    let data: JSONValue = .array([
        ["node": "Stories"], ["node": "Crime", "parent": "Stories", "value": 34], ["node": "Love", "parent": "Stories", "value": 28], ["node": "Poems", "parent": "Stories", "value": 16],
        ["node": "Facts"], ["node": "History", "parent": "Facts", "value": 22],
        ["node": "Nature", "parent": "Facts"], ["node": "Birds", "parent": "Nature", "value": 8], ["node": "Trees", "parent": "Nature", "value": 11],
        ["node": "Kids"], ["node": "Tales", "parent": "Kids", "value": 26], ["node": "Comics", "parent": "Kids", "value": 17],
    ])
    let panel = try ChartPlan(ChartRequest(selector: "trees/hierarchy-layout/radial-hierarchy", data: data, context: ["unit": "books"])).panels[0]
    let t = PlotTransform(panel: panel, frame: PlanRect(x: 0, y: 0, width: 346, height: 346))
    let labels = panel.layers.flatMap { layer -> [Layer.Label] in if case .labels(let labels) = layer { labels } else { [] } }
    let omitted = LabelLayout.place(labels, in: t, bounds: t.frame) { (Double($0.text.count) * 6.2, 15) }.omitted.map(\.text)
    #expect(omitted == [])
}
