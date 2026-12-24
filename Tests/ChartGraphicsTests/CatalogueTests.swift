// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
import Foundation
import Testing

private let gauge = "keyed-measures/gauge/bounded-value-gauge"
private let rings = "keyed-measures/gauge/concentric-progress-rings"
private let pictures = "multivariate-observations/scatter/image-scatter"
private let hierarchy = "trees/hierarchy-layout/radial-hierarchy"
private let states = "indexed-series/state-timing/state-timing-traces"
private let events = "indexed-series/timeline/ordered-event-timeline"

private func catalogueExample(_ selector: String) throws -> ChartRequest {
    let example = try ChartContract.contract(for: selector).example
    return ChartRequest(selector: selector, data: example.data, context: example.context, parameters: example.parameters)
}

private func issue(_ selector: String, _ data: JSONValue, _ context: JSONValue = [:]) -> ChartIssue? {
    do { _ = try ChartPlan(ChartRequest(selector: selector, data: data, context: context)); return nil } catch { return error as? ChartIssue }
}

/// The catalogue may change an example or tighten a schema in any release. Its own examples have to draw.
@Test func catalogueExamplesDraw() throws {
    for (selector, contract) in try ChartContract.all().sorted(by: { $0.key < $1.key }) {
        do {
            let request = try catalogueExample(selector), plan = try ChartPlan(request)
            #expect(PlanAudit.problems(plan).isEmpty, "\(selector)")
            #expect(plan.table.columns == contract.schemas.fields, "\(selector)")
            #expect(plan.table.rows.count == request.data.arrayValue?.count, "\(selector)")
            #expect(plan.summary.hasPrefix(contract.purpose), "\(selector)")
        } catch { Issue.record("\(selector): \(error)") }
    }
}

@Test func everyKeywordOfTheContractsIsChecked() throws {
    for (selector, contract) in try ChartContract.all() {
        for schema in [contract.dataSchema, contract.contextSchema, contract.parameterSchema] {
            #expect(SchemaValidator.unsupported(in: schema).isEmpty, "\(selector)")
        }
    }
}

@Test func earlierInputsDiffer() throws {
    let earlier = try InputSchemas.earlier.get(), contracts = try ChartContract.all()
    #expect(earlier.count == 35)
    for (selector, schemas) in earlier {
        let current = try #require(contracts[selector]).schemas
        #expect((schemas.dataSchema, schemas.contextSchema, schemas.parameterSchema) != (current.dataSchema, current.contextSchema, current.parameterSchema), "\(selector)")
    }
}

/// One chart in both formats gives the same marks.
@Test func bothFormatsDrawTheSame() throws {
    func same(_ selector: String, _ data: JSONValue, _ context: JSONValue, as earlier: JSONValue, _ earlierContext: JSONValue) throws {
        let new = try ChartPlan(ChartRequest(selector: selector, data: data, context: context))
        let old = try ChartPlan(ChartRequest(selector: selector, data: earlier, context: earlierContext))
        #expect(new.panels == old.panels, "\(selector)")
        #expect(new.legend == old.legend, "\(selector)")
    }
    try same(gauge, [["label": "Tank", "value": 310]], ["minimum": 50, "maximum": 450, "unit": "l"],
             as: [["name": "Tank", "value": 310, "lower": 50, "upper": 450]], ["unit": "l", "overflowPolicy": "reject"])
    try same(rings, [["category": "Steps", "value": 7, "maximum": 10]], [:],
             as: [["name": "Steps", "value": 7, "lower": 0, "upper": 10, "unit": "k"]], ["overflowPolicy": "reject"])
    try same(states, [["signal": "A", "time": 0, "state": "on"], ["signal": "A", "time": 2, "state": "off"]], ["unit": "s", "end": 3],
             as: [["trace": "A", "start": 0, "end": 2, "state": "on"], ["trace": "A", "start": 2, "end": 3, "state": "off"]], ["unit": "s"])
    try same(hierarchy, [["node": "x", "parent": "a", "value": 3], ["node": "a"], ["node": "b", "value": 1]], ["unit": "visits"],
             as: [["node": "x", "parent": "a", "depth": 2, "weight": 3], ["node": "a", "parent": "visits", "depth": 1, "weight": 3],
                  ["node": "b", "parent": "visits", "depth": 1, "weight": 1], ["node": "visits", "parent": "-", "depth": 0, "weight": 4]],
             ["rootSentinel": "-", "weightUnit": "visits"])
}

private func labels(_ plan: ChartPlan) -> [Layer.Label] {
    plan.panels.flatMap(\.layers).flatMap { layer -> [Layer.Label] in if case .labels(let labels) = layer { labels } else { [] } }
}

@Test func periodsAndSectionsAreDrawn() throws {
    let data: JSONValue = [["period": "Dawn", "event": "a", "section": "Early"], ["period": "Noon", "event": "b", "section": "Early"],
                           ["period": "Noon", "event": "c", "section": "Early"], ["period": "Dusk", "event": "d", "section": "Late"]]
    let plan = try ChartPlan(ChartRequest(selector: events, data: data, context: [:]))
    #expect(plan.panels[0].x.ticks == [Tick(1, "Dawn"), Tick(2, "Noon"), Tick(3, "Dusk")])
    #expect(plan.panels[0].x.title.isEmpty)
    #expect(Set(labels(plan).map(\.text)) == ["a", "b", "c", "d", "Early", "Late"])
    let early = try #require(labels(plan).first { $0.text == "Early" })
    #expect(early.x == .number(1.5))
    // The heading stands above every event.
    #expect(labels(plan).filter { $0.text.count == 1 }.allSatisfy { label in
        guard case .number(let event) = label.y, case .number(let heading) = early.y else { return false }
        return event < heading
    })
    let ranges = plan.panels[0].layers.flatMap { layer -> [Layer.Rule] in if case .rules(let rules) = layer { rules } else { [] } }
        .filter { $0.direction == .horizontal && $0.from != nil }
    #expect(ranges.map { [$0.from, $0.to] } == [[0.6, 2.4], [2.6, 3.4]])
    #expect(plan.diagnostics.isEmpty && PlanAudit.problems(plan).isEmpty)

    let long = JSONValue.array((1...70).map { ["period": .string("Day \($0)"), "event": .string("e\($0)")] })
    let many = try ChartPlan(ChartRequest(selector: events, data: long, context: [:]))
    #expect(many.panels[0].x.ticks.count <= 30)
    #expect(many.diagnostics.contains { $0.kind == .invisible && $0.message.contains("of 70 periods") })
}

@Test func zonesOfTheGaugeAreDrawn() throws {
    let data: JSONValue = [["label": "Boiler", "value": 1.8]]
    let plan = try ChartPlan(ChartRequest(selector: gauge, data: data, context: ["minimum": 0, "maximum": 4, "unit": "bar", "zones": [["upTo": 1], ["upTo": 2], ["upTo": 4]]]))
    let shapes = plan.panels[0].layers.flatMap { layer -> [Layer.Shape] in if case .shapes(let shapes) = layer { shapes } else { [] } }
    let marks = shapes.filter { $0.id.hasPrefix("zone") }
    #expect(marks.count == 2)
    // Half of the scale is the top of the arc.
    guard case .move(let start) = marks[1].steps[0], case .line(let end) = marks[1].steps[1] else { Issue.record("a mark is a line"); return }
    #expect(abs(start.x) < 1e-9 && abs(end.x) < 1e-9 && start.y >= 1 && end.y > start.y)
    #expect(labels(plan).map(\.text).contains("2") && labels(plan).filter { $0.text == "4" }.count == 1)
    #expect(plan.items[0].value.contains("in the zone from 1 to 2"))
    #expect(plan.diagnostics.isEmpty && PlanAudit.problems(plan).isEmpty)
    // A single zone is the whole scale and has no limit inside.
    let whole = try ChartPlan(ChartRequest(selector: gauge, data: data, context: ["minimum": 0, "maximum": 4, "unit": "bar", "zones": [["upTo": 4]]]))
    let plain = try ChartPlan(ChartRequest(selector: gauge, data: data, context: ["minimum": 0, "maximum": 4, "unit": "bar"]))
    #expect(whole.panels == plain.panels)
}

@Test func eightRingsAreDrawn() throws {
    func rows(_ count: Int) -> JSONValue { .array((1...count).map { ["category": .string("Goal \($0)"), "value": .number(Double($0)), "maximum": 10] }) }
    let plan = try ChartPlan(ChartRequest(selector: rings, data: rows(8), context: [:]))
    #expect(plan.items.count == 8 && PlanAudit.problems(plan).isEmpty)
    #expect(issue(rings, rows(9)) != nil)
}

@Test func picturesTogetherHaveALimit() throws {
    let image = JSONValue.string("data:image/png;base64," + String(repeating: "A", count: 399_000))
    let context: JSONValue = ["xUnit": "a", "yUnit": "b", "pictures": [["picture": "p", "image": image]]]
    func rows(_ count: Int) -> JSONValue { .array((1...count).map { ["x": .number(Double($0)), "y": 1, "asset": "p"] }) }
    #expect(issue(pictures, rows(7), context) == nil)
    let found = issue(pictures, rows(8), context)
    #expect(found?.code == .limit && found?.path == "/context/pictures")
}

@Test func whatIsNotDrawnIsReported() throws {
    let plan = try ChartPlan(ChartRequest(selector: states, data: [["signal": "A", "time": 0, "state": "on"], ["signal": "A", "time": 2, "state": "off"]], context: ["unit": "s"]))
    #expect(plan.items.count == 1 && plan.table.rows.count == 2)
    #expect(plan.diagnostics.contains { $0.kind == .invisible && $0.message.contains("A off") })
}

/// Rules that a schema cannot say, with the place in the caller's own fields.
@Test func catalogueRulesAreChecked() throws {
    let cases: [(String, JSONValue, JSONValue, ChartIssue.Code, String)] = [
        (gauge, [["label": "a", "value": 5]], ["minimum": 0, "maximum": 4, "unit": "u"], .range, "/data/0/value"),
        (gauge, [["label": "a", "value": 4]], ["minimum": 4, "maximum": 4, "unit": "u"], .declaration, "/context/maximum"),
        (gauge, [["label": "a", "value": 1]], ["minimum": 0, "maximum": 4, "unit": "u", "zones": [["upTo": 3]]], .declaration, "/context/zones"),
        (rings, [["category": "a", "value": 3, "maximum": 2]], [:], .range, "/data/0/value"),
        (hierarchy, [["node": "a", "parent": "b"], ["node": "b", "parent": "a"]], ["unit": "u"], .reference, "/data/0/parent"),
        (hierarchy, [["node": "a", "parent": "z", "value": 1]], ["unit": "u"], .reference, "/data/0/parent"),
        (hierarchy, [["node": "a"]], ["unit": "u"], .incomplete, "/data/0/value"),
        (hierarchy, [["node": "a", "value": 1], ["node": "b", "parent": "a", "value": 1]], ["unit": "u"], .incomplete, "/data/0/value"),
        (states, [["signal": "a", "time": 1, "state": "x"], ["signal": "a", "time": 1, "state": "y"]], ["unit": "s", "end": 3], .duplicate, "/data/1/time"),
        (states, [["signal": "a", "time": 2, "state": "x"], ["signal": "a", "time": 1, "state": "y"]], ["unit": "s", "end": 3], .order, "/data/1/time"),
        (states, [["signal": "a", "time": 4, "state": "x"]], ["unit": "s", "end": 3], .range, "/data/0/time"),
        (states, [["signal": "a", "time": 0, "state": "x"], ["signal": "b", "time": 1, "state": "y"]], ["unit": "s", "end": 3], .incomplete, "/data/1/time"),
        (states, [["signal": "a", "time": 0, "state": "x"]], ["unit": "s"], .incomplete, "/context/end"),
        (events, [["period": "1", "event": "a"], ["period": "2", "event": "b"], ["period": "1", "event": "c"]], [:], .order, "/data/2/period"),
        (events, [["period": "1", "event": "a"], ["period": "1", "event": "a"]], [:], .duplicate, "/data/1/event"),
        (events, [["period": "1", "event": "a", "section": "s"], ["period": "2", "event": "b"]], [:], .incomplete, "/data/1/section"),
        // The error speaks about the format whose names the request uses.
        (states, [["trace": "a", "start": 0, "state": "x"]], ["unit": "s"], .schema, "/data/0"),
        (states, [["signal": "a", "time": 0]], ["unit": "s"], .schema, "/data/0"),
    ]
    for (selector, data, context, code, path) in cases {
        let found = issue(selector, data, context)
        #expect(found?.code == code && found?.path == path, "\(selector): \(String(describing: found))")
    }
    #expect(issue(states, [["trace": "a", "start": 0, "state": "x"]], ["unit": "s"])?.message == "missing field 'end'")
    var request = try catalogueExample(pictures)
    request.data = [["x": 1, "y": 1, "asset": "zebra"]]
    #expect(throws: ChartIssue.self) { try ChartPlan(request) }
}

@Test func textRulesOfTheContracts() throws {
    let line: JSONValue = ["type": "string", "maxLength": 3, "pattern": "^[^\\r\\n]+$"]
    func accepts(_ text: String) -> Bool { (try? SchemaValidator.validate(.string(text), line, path: "/")) != nil }
    #expect(accepts("abc") && accepts("äöü"))
    #expect(!accepts("abcd") && !accepts("a\n") && !accepts("a\nb") && !accepts(""))
    #expect(throws: ChartIssue.self) { try SchemaValidator.validate([1, 2, 3], ["type": "array", "maxItems": 2], path: "/") }
}
