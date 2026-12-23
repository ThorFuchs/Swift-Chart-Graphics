// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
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
    var request = try ChartRequest.example("indexed-series/line/gapped-line")
    request.data = [["x": 0, "y": 1], ["x": 1, "y": 2], ["x": 2, "y": .null], ["x": 3, "y": 4], ["x": 4, "y": 5]]
    let plan = try ChartPlan(request)
    let lines = plan.panels[0].layers.flatMap { layer -> [Layer.Line] in if case .lines(let l) = layer { l } else { [] } }
    #expect(lines.map(\.points.count) == [2, 2])
    #expect(plan.diagnostics.contains { $0.kind == .missing })
    #expect(plan.table.rows[2][1] == "")
}

@Test func numberTextFollowsTheRequestOnly() throws {
    let german = ChartNumberFormat.german
    #expect(german.string(1234567.5) == "1.234.570" || german.string(1234567.5).hasPrefix("1.234.56"))
    #expect(german.string(-0.25) == "\u{2212}0,25")
    #expect(ChartNumberFormat.posix.string(1234) == "1234")
    #expect(ChartNumberFormat.posix.string(0.1 + 0.2) == "0.3")
    let request = try ChartRequest.example("sample-populations/histogram/empirical-cdf")
    let plan = try ChartPlan(request, format: .german)
    #expect(plan.panels[0].y.ticks.contains { $0.label.contains(",") } || plan.panels[0].y.ticks.contains { $0.label.contains("%") })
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
