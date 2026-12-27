// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
import Foundation
import Testing

private let combined = "indexed-series/bar/combined-period-series"
private let pareto = "keyed-measures/bar/pareto-column"

private func series(_ name: String, _ mark: String, _ axis: String = "left") -> JSONValue {
    ["name": .string(name), "mark": .string(mark), "axis": .string(axis)]
}

/// Three periods. A missing number is a gap.
private func request(_ members: [(JSONValue, [Double?])], right: String? = nil, parameters: [String: JSONValue] = [:]) -> ChartRequest {
    let periods = ["P1", "P2", "P3"]
    var context: [String: JSONValue] = ["leftUnit": "EUR", "periodMeaning": "months", "periodOrder": .array(periods.map { .string($0) }), "series": .array(members.map(\.0))]
    if let right { context["rightUnit"] = .string(right) }
    let rows = members.flatMap { member, values in
        zip(periods, values).compactMap { period, value in
            value.map { JSONValue.object(["period": .string(period), "series": member["name"] ?? .null, "value": .number($0)]) }
        }
    }
    return ChartRequest(selector: combined, data: .array(rows), context: .object(context), parameters: .object(parameters))
}

private func bars(_ plan: ChartPlan) -> [Layer.Bar] {
    plan.panels[0].layers.flatMap { layer -> [Layer.Bar] in if case .bars(let bars, _) = layer { bars } else { [] } }
}

private func lines(_ plan: ChartPlan) -> [Layer.Line] {
    plan.panels[0].layers.flatMap { layer -> [Layer.Line] in if case .lines(let lines) = layer { lines } else { [] } }
}

private func code(_ request: ChartRequest) -> ChartIssue.Code? {
    do { _ = try ChartPlan(request); return nil } catch { return (error as? ChartIssue)?.code }
}

@Test func twoScalesShareTheirGridAndTheirZero() throws {
    typealias Need = TwinTicks.Need
    for needs in [[Need(low: 0, high: 87, fits: false), Need(low: 0, high: 0.043, fits: false)],
                  [Need(low: -18, high: 31, fits: false), Need(low: 0, high: 7, fits: false)],
                  [Need(low: -40, high: -3, fits: false), Need(low: 0, high: 900, fits: false)],
                  [Need(low: 0, high: 12, fits: false), Need(low: 996, high: 1013, fits: true)],
                  [Need(low: 5, high: 5, fits: true), Need(low: 0, high: 0, fits: false)]] {
        let scales = TwinTicks.scales(needs)
        #expect(scales.count == 2 && scales[0].count == scales[1].count)
        for (scale, need) in zip(scales, needs) {
            #expect(scale.lower <= need.low && scale.upper >= need.high, "\(need)")
            #expect(zip(scale.values, scale.values.dropFirst()).allSatisfy { $0 < $1 })
        }
        if !needs.contains(where: \.fits) { #expect(scales[0].first == scales[1].first && scales[0].values.contains(0)) }
    }
}

@Test func combinedSeriesStandOnTheirOwnScale() throws {
    let plan = try ChartPlan(request([(series("Sales", "column"), [30, -10, 20]), (series("Rate", "line", "right"), [4, 6, 5])], right: "percent"))
    let panel = plan.panels[0], trailing = try #require(panel.trailing)
    #expect(PlanAudit.problems(plan).isEmpty)
    #expect(trailing.title == "percent" && trailing.ticks.map(\.value) == panel.y.ticks.map(\.value))
    #expect(trailing.ticks.first { $0.value == 0 }?.label == "0")
    // Four percent lie where the scale at the right says so.
    let labels = trailing.ticks.compactMap { tick in Double(tick.label.replacingOccurrences(of: "\u{2212}", with: "-")).map { (tick.value, $0) } }
    let unit = (labels[1].0 - labels[0].0) / (labels[1].1 - labels[0].1)
    let first = try #require(lines(plan).first?.points.first)
    #expect(abs(first.y - 4 * unit) < 1e-9)
    #expect(plan.legend.map(\.label) == ["Sales", "Rate (right)"])
}

@Test func combinedColumnsStackAwayFromZero() throws {
    let members = [(series("A", "column"), [10, -5, 3] as [Double?]), (series("B", "column"), [4, -2, -1])]
    let stacked = try bars(ChartPlan(request(members, parameters: ["columns": "stacked"])))
    #expect(stacked.filter { $0.category == "P1" }.map { [$0.start, $0.end] } == [[0, 10], [10, 14]])
    #expect(stacked.filter { $0.category == "P2" }.map { [$0.start, $0.end] } == [[0, -5], [-5, -7]])
    #expect(stacked.filter { $0.category == "P3" }.map { [$0.start, $0.end] } == [[0, 3], [0, -1]])
    #expect(stacked.allSatisfy { $0.dodge == nil })
    let grouped = try bars(ChartPlan(request(members)))
    #expect(grouped.allSatisfy { $0.start == 0 && $0.dodge != nil })
}

@Test func combinedLinesBreakAtGaps() throws {
    let plan = try ChartPlan(request([(series("A", "column"), [1, 2, 3]), (series("B", "line"), [1, nil, 3])]))
    #expect(lines(plan).isEmpty)
    #expect(plan.diagnostics.contains { $0.message.contains("B · P2") })
    #expect(plan.panels[0].trailing == nil)
}

@Test func combinedRefusesWhatItCannotShow() {
    let left = (series("A", "column"), [1, 2, 3] as [Double?]), right = (series("B", "column", "right"), [1, 2, 3] as [Double?])
    let more = (series("C", "line"), [1, 2, 3] as [Double?]), moreRight = (series("C", "line", "right"), [1, 2, 3] as [Double?])
    #expect(code(request([left, right])) == .declaration)
    #expect(code(request([left, more], right: "percent")) == .declaration)
    #expect(code(request([right, moreRight], right: "percent")) == .declaration)
    #expect(code(request([left, right], right: "percent", parameters: ["columns": "stacked"])) == .declaration)
    #expect(code(request([left, more], parameters: ["leftAxis": "data"])) == .unsupported)
    #expect(code(request([left, (series("C", "line"), [1, nil, nil])])) == .incomplete)
    // Lines alone may leave out zero.
    #expect(code(request([more, (series("D", "line"), [101, 102, 103])], parameters: ["leftAxis": "data"])) == nil)
}

private func causes(_ values: [(String, Double)], rest: String? = nil, parameters: [String: JSONValue] = [:]) -> ChartRequest {
    ChartRequest(selector: pareto, data: .array(values.map { ["category": .string($0.0), "value": .number($0.1)] }),
                 context: rest.map { ["unit": "cases", "restCategory": .string($0)] } ?? ["unit": "cases"], parameters: .object(parameters))
}

@Test func paretoSortsAndAddsUp() throws {
    let plan = try ChartPlan(causes([("a", 5), ("rest", 40), ("b", 30), ("c", 5), ("d", 20)], rest: "rest"))
    #expect(plan.panels[0].x.scale == .category(["b", "d", "a", "c", "rest"]))
    #expect(lines(plan)[0].points.map(\.y) == [30, 50, 55, 60, 100])
    // Eighty percent are only reached with the rest.
    #expect(bars(plan).allSatisfy { $0.paint.opacity == 1 })
    let half = try ChartPlan(causes([("a", 5), ("b", 30), ("d", 20)], parameters: ["reference": 0.6]))
    #expect(bars(half).map(\.paint.opacity) == [1, 1, 0.4])
    #expect(half.panels[0].trailing?.ticks.last?.label == "100 %")
    let bare = try ChartPlan(causes([("a", 5), ("b", 30), ("d", 20)], parameters: ["showReference": false]))
    #expect(bars(bare).allSatisfy { $0.paint.opacity == 1 })
    #expect(code(causes([("a", 0), ("b", 0)])) == .sum)
}

@Test func paretoReferenceStepsBack() throws {
    let plan = try ChartPlan(causes([("a", 5), ("b", 30), ("d", 20)]))
    let drawn = plan.finished(0, .refined, width: 600, height: 350) { text, _ in (Double(text.count) * 6.5, 15) }
    let dashed = drawn.panel.layers.flatMap { layer -> [Layer.Rule] in if case .rules(let rules) = layer { rules } else { [] } }.filter { !$0.stroke.dash.isEmpty }
    #expect(dashed.map(\.paint.role) == [.muted])
}

@Test func paretoEndsAtTheWhole() throws {
    let plan = try ChartPlan(causes((1...10).map { ("c\($0)", 0.1) }))
    let line = lines(plan)[0].points
    #expect(PlanAudit.problems(plan).isEmpty)
    if case .number(_, let upper) = plan.panels[0].y.scale { #expect(line.last?.y == upper) }
}

@Test func pricesDrawAmountsBelow() throws {
    let selector = "indexed-series/financial/price-with-volume"
    let plan = try ChartPlan(.example(selector)), panel = plan.panels[0]
    let amounts = bars(plan).filter { $0.standsOnStart == true }
    let lowest = try #require(try ChartRequest.example(selector).data.arrayValue?.compactMap { $0["low"]?.numberValue }.min())
    #expect(amounts.count == 4 && amounts.allSatisfy { $0.end < lowest })
    #expect(panel.trailing?.title == "thousand shares")
    // Without opening prices a tick shows the close, and there is no rise or fall to explain.
    var closed = try ChartRequest.example(selector)
    closed.data = .array(closed.data.arrayValue?.map { row in .object((row.objectValue ?? [:]).filter { $0.key != "open" }) } ?? [])
    let ticks = try ChartPlan(closed)
    #expect(ticks.legend.isEmpty && bars(ticks).allSatisfy { $0.standsOnStart == true })
    #expect(PlanAudit.problems(ticks).isEmpty)
}

@Test func groupedBubblesReportWhatHasNoArea() throws {
    var request = try ChartRequest.example("multivariate-observations/scatter/grouped-area-bubble")
    var rows = request.data.arrayValue ?? [], first = rows[0].objectValue ?? [:]
    first["size"] = 0
    rows[0] = .object(first)
    request.data = .array(rows)
    let plan = try ChartPlan(request)
    #expect(plan.diagnostics.contains { $0.message.contains("size zero") })
    #expect(plan.legend.map(\.label) == ["Filter", "Capsule", "Espresso"])
}

/// Many rows, long names, negative values, gaps and ties. The Mac draws the same files.
@Test func hardCasesAreSound() throws {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Examples/Pilot").standardized
    let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("60-") }
    #expect(files.count == 11)
    for file in files {
        let plan = try ChartPlan(JSONDecoder().decode(ChartRequest.self, from: Data(contentsOf: file)))
        #expect(PlanAudit.problems(plan).isEmpty, "\(file.lastPathComponent)")
    }
}
