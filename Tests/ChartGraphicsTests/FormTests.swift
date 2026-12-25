// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
import Foundation
import Testing

/// The example of the contract, as it is and with one parameter changed.
private func forms(_ selector: String, _ parameter: String, _ value: JSONValue, data: JSONValue? = nil) throws -> (plain: ChartPlan, other: ChartPlan) {
    let example = try ChartContract.contract(for: selector).example
    var request = ChartRequest(selector: selector, data: data ?? example.data, context: example.context, parameters: example.parameters)
    let plain = try ChartPlan(request)
    var parameters = request.parameters.objectValue ?? [:]
    parameters[parameter] = value
    request.parameters = .object(parameters)
    let other = try ChartPlan(request)
    #expect(PlanAudit.problems(plain).isEmpty && PlanAudit.problems(other).isEmpty)
    // The same data, told the same way.
    #expect(plain.table == other.table && plain.items.map(\.label) == other.items.map(\.label) && plain.items.map(\.value) == other.items.map(\.value))
    return (plain, other)
}

@Test func groupedBarsRunHorizontally() throws {
    let (plain, other) = try forms("keyed-measures/bar/grouped-column", "orientation", "horizontal")
    #expect(other.panels[0].x == plain.panels[0].y && other.panels[0].y == plain.panels[0].x)
    guard case .bars(let columns, false) = plain.panels[0].layers[0], case .bars(let bars, true) = other.panels[0].layers[0] else {
        Issue.record("no bars"); return
    }
    #expect(bars == columns && other.legend == plain.legend)
    #expect(zip(plain.items, other.items).allSatisfy { $0.x == $1.y && $0.y == $1.x })
}

/// The smallest x is on top, the values run to the right, and a gap stays a gap.
@Test(arguments: [[["x": 10, "y": 3], ["x": 20, "y": 5], ["x": 40, "y": 4]],
                  [["x": 10, "y": 3], ["x": 20, "y": 5], ["x": 30, "y": nil], ["x": 40, "y": 4], ["x": 50, "y": 4]]] as [JSONValue])
func aLineRunsDown(_ data: JSONValue) throws {
    let (plain, other) = try forms("indexed-series/line/numeric-line", "orientation", "vertical", data: data)
    func lines(_ plan: ChartPlan) -> [Layer.Line] { plan.panels[0].layers.flatMap { layer -> [Layer.Line] in if case .lines(let l) = layer { l } else { [] } } }
    #expect(lines(other).map(\.points) == lines(plain).map { $0.points.map { PlanPoint($0.y, -$0.x) } })
    let axis = other.panels[0].y, before = plain.panels[0].x
    #expect(other.panels[0].x == plain.panels[0].y && axis.title == before.title)
    #expect(axis.ticks.map(\.label) == before.ticks.reversed().map(\.label) && axis.ticks.map(\.value) == before.ticks.reversed().map { -$0.value })
    let top = PlotTransform(panel: other.panels[0], frame: PlanRect(x: 0, y: 0, width: 100, height: 100))
    let places = other.items.compactMap { top.y($0.y) }
    #expect(places.count == other.items.count && places == places.sorted())
}

@Test func histogramsAsLinesPassTheMiddles() throws {
    let (plain, other) = try forms("sample-populations/histogram/overlapping-frequency-histogram", "mark", "lines")
    let lines = other.panels[0].layers.flatMap { layer -> [Layer.Line] in if case .lines(let l) = layer { l } else { [] } }
    #expect(lines.flatMap(\.points).map { PlanValue.number($0.x) } == other.items.map(\.x) && other.items.map(\.x) == plain.items.map(\.x))
    #expect(lines.count == other.legend.count && Set(lines.map(\.stroke)).count == lines.count)
    #expect(!other.panels[0].layers.contains { if case .blocks = $0 { true } else { false } })
    #expect(other.panels[0].x == plain.panels[0].x && other.panels[0].y == plain.panels[0].y)
}

@Test func mirroredColumnsReachAsFarBelowZero() throws {
    let selector = "indexed-series/bar/temporal-period-column"
    let (plain, other) = try forms(selector, "mirrored", true)
    func blocks(_ plan: ChartPlan) -> [Layer.Block] { plan.panels[0].layers.flatMap { layer -> [Layer.Block] in if case .blocks(let b) = layer { b } else { [] } } }
    #expect(blocks(other).allSatisfy { $0.y1 == -$0.y2 } && blocks(other).map(\.y2) == blocks(plain).map(\.y2))
    // Both halves of the axis carry the original positive numbers.
    let ticks = other.panels[0].y.ticks
    #expect(ticks.map(\.label) == ticks.reversed().map(\.label) && !ticks.contains { $0.label.hasPrefix("-") || $0.label.hasPrefix("−") })
    #expect(Set(ticks.map(\.value)).count == ticks.count && ticks.contains { $0.value == 0 })
    let example = try ChartContract.contract(for: selector).example
    let negative: JSONValue = [["start": "2026-01-01", "end": "2026-02-01", "value": -3]]
    #expect(throws: ChartIssue.self) {
        try ChartPlan(ChartRequest(selector: selector, data: negative, context: example.context, parameters: ["mirrored": true]))
    }
}
