// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import Testing

/// The labels of a funnel whose widest stage is 100.
private func labels(_ selector: String, _ rows: [JSONValue], _ order: JSONValue) throws -> [Layer.Label] {
    let plan = try ChartPlan(ChartRequest(selector: selector, data: .array(rows), context: ["unit": "people", "order": order]))
    return plan.panels[0].layers.flatMap { layer -> [Layer.Label] in if case .labels(let l) = layer { l } else { [] } }
}

@Test func theTextOfANarrowStageStandsBesideIt() throws {
    let out = try labels("indexed-series/funnel/ordered-stage-funnel",
                         [["stage": "Visit", "value": 100], ["stage": "Order", "value": 10], ["stage": "Return", "value": 0]], ["Visit", "Order", "Return"])
    #expect(out.map(\.x) == [.number(0), .number(5), .number(0)])
    #expect(out.map(\.anchor) == [.center, .trailing, .trailing])
    #expect(out.map(\.paint.role) == [.contrast(on: .area), .label, .label])
}

@Test func theTextOfANarrowStageClearsItsTarget() throws {
    let out = try labels("indexed-series/funnel/stage-funnel-comparison",
                         [["stage": "Visit", "value": 90, "target": 100], ["stage": "Order", "value": 10, "target": 20], ["stage": "Return", "value": 10, "target": 90]],
                         ["Visit", "Order", "Return"])
    // Beyond the target of "Order"; within that of "Return", which leaves no room at its side.
    #expect(out.map(\.x) == [.number(0), .number(10), .number(5)])
}
