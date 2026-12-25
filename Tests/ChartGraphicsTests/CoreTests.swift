// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import Foundation
import Testing

@Test func qualifiedInventory() throws {
    let list = try ChartProfile.catalog()
    #expect(list.count == 130)
    #expect(list.filter { $0.grade == "A" }.count == 41)
    #expect(list.filter { $0.grade == "B" }.count == 89)
    #expect(list.filter(\.overlay).count == 26)
    #expect(list.filter { $0.spec == "-" }.count == 31)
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
