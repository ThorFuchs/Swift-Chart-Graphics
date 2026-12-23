// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import Foundation
import Testing

@Test func qualifiedInventory() throws {
    let list = try ChartProfile.catalog()
    #expect(list.count == 134)
    #expect(list.filter { $0.grade == "A" }.count == 42)
    #expect(list.filter { $0.grade == "B" }.count == 92)
    #expect(list.filter(\.overlay).count == 26)
    #expect(list.filter { $0.spec == "-" }.count == 30)
    #expect(list.filter { $0.id.hasSuffix("/point-interval-estimate") }.count == 2)
    #expect(Set(try ChartContract.all().keys) == Set(list.map(\.id)))
}

private func selectors() -> [String] { ((try? ChartProfile.catalog()) ?? []).map(\.id) }

/// Invariants every plan has to keep, whatever its profile.
@Test(arguments: selectors()) func contractExample(_ selector: String) throws {
    let request = try ChartRequest.example(selector)
    let plan = try ChartPlan(request)
    #expect(plan.selector == selector)
    #expect(!plan.panels.isEmpty)
    #expect(plan.panels.contains { !$0.layers.isEmpty })
    #expect(!plan.items.isEmpty)
    #expect(!plan.summary.isEmpty)
    #expect(Set(plan.items.map(\.id)).count == plan.items.count)
    #expect(plan.table.rows.count == request.data.arrayValue?.count)
    // Same input, same plan; and the plan survives its own encoding.
    #expect(try ChartPlan(request) == plan)
    #expect(try JSONDecoder().decode(ChartPlan.self, from: Data(plan.debugJSON().utf8)) == plan)
    for problem in PlanAudit.problems(plan) { Issue.record("\(problem)") }
}
