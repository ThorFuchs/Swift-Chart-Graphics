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
    try same(events, [["period": "1998", "event": "a"], ["period": "2003", "event": "b"], ["period": "2003", "event": "c"]], [:],
             as: [["index": 1, "label": "1998: a"], ["index": 2, "label": "2003: b"], ["index": 2, "label": "2003: c"]], ["domain": "ordinal"])
    try same(hierarchy, [["node": "x", "parent": "a", "value": 3], ["node": "a"], ["node": "b", "value": 1]], ["unit": "visits"],
             as: [["node": "x", "parent": "a", "depth": 2, "weight": 3], ["node": "a", "parent": "visits", "depth": 1, "weight": 3],
                  ["node": "b", "parent": "visits", "depth": 1, "weight": 1], ["node": "visits", "parent": "-", "depth": 0, "weight": 4]],
             ["rootSentinel": "-", "weightUnit": "visits"])
}

@Test func whatIsNotDrawnIsReported() throws {
    for selector in [gauge, events] {
        #expect(try ChartPlan(catalogueExample(selector)).diagnostics.contains { $0.message.contains("not drawn") }, "\(selector)")
    }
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
