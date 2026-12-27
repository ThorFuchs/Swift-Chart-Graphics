// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
import Foundation
import Testing

private let column = "keyed-measures/bar/vertical-category-column", ranked = "keyed-measures/bar/horizontal-ranked-bar", stacked = "keyed-measures/bar/stacked-absolute-column"
private let lines = "indexed-series/line/numeric-multiseries-line"

private func measure(_ text: String, _ role: TextRole) -> (width: Double, height: Double) {
    let size = role == .chartTitle ? 1.5 : 1, lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    return (Double(lines.map(\.count).max() ?? 0) * 5.5 * size, 12 * size * Double(lines.count))
}
private func columns(_ values: KeyValuePairs<String, Double>, _ selector: String = column, table: JSONValue? = true, valueBreak: JSONValue? = nil, annotations: JSONValue? = nil) -> ChartRequest {
    ChartRequest(selector: selector, data: .array(values.map { ["category": .string($0), "value": .number($1)] }),
                 context: ["unit": "million euros", "categoryOrder": .array(values.map { .string($0.key) })], annotations: annotations, valueBreak: valueBreak, dataTable: table)
}
private let years = ["2023", "2024", "2025"]
private func stack(_ values: [[Double]] = [[38.1, 11.4, 6.2], [36.4, 14, 7.1], [35.2, 17.25, 8.4]], table: JSONValue = ["total": true], valueBreak: JSONValue? = nil) -> ChartRequest {
    let parts = ["Shops", "Online", "Service"]
    let data = zip(years, values).flatMap { year, own in zip(parts, own).map { ["category": .string(year), "segment": .string($0), "value": .number($1)] as JSONValue } }
    return ChartRequest(selector: stacked, data: .array(data), context: ["unit": "million euros", "categoryOrder": .array(years.map { .string($0) }), "segmentOrder": .array(parts.map { .string($0) })],
                        valueBreak: valueBreak, dataTable: table)
}
private func example(_ selector: String, _ table: JSONValue? = true) throws -> ChartRequest {
    let example = try ChartContract.contract(for: selector).example
    return ChartRequest(selector: selector, data: example.data, context: example.context, parameters: example.parameters, dataTable: table)
}
private func issue(_ request: ChartRequest) -> String {
    do { _ = try ChartPlan(request); return "accepted" } catch let issue as ChartIssue { return "\(issue.code.rawValue) \(issue.path)" } catch { return "\(error)" }
}
private func table(_ request: ChartRequest, _ format: ChartNumberFormat = .posix) throws -> DataTable { try #require(try ChartPlan(request, format: format).dataTable) }

/// The table with a plot in the room that is left for it, as the view lays it out.
private func drawn(_ request: ChartRequest, _ finish: ChartFinish = .refined, width: Double = 456, height: Double = 246) throws -> (panel: FinishedPanel, frame: PlanRect, transform: PlotTransform, table: TableLayout.Drawing) {
    let plan = try ChartPlan(request), out = plan.finished(0, finish, width: width, height: height, measure: measure), room = try #require(out.tableRoom)
    let frame = PlanRect(x: room.leading, y: room.top + 16, width: width - room.leading - room.trailing, height: height - room.top - room.bottom - 16 - (out.panel.x.hidden ? 0 : 19))
    let t = PlotTransform(panel: out.panel, frame: frame)
    return (out, frame, t, TableLayout.drawing(out, in: t, legend: plan.finishedLegend(finish), measure: measure))
}

// MARK: The numbers

@Test func aTableHasTheNumbersOfTheChart() throws {
    let all = try table(stack(), .german)
    #expect(!all.isBeside && all.slots.map(\.name) == years)
    // The upper piece of a stack is the upper row, and one unit has one number of decimal places.
    #expect(all.lines.map(\.name) == ["Service", "Online", "Shops", "Total"])
    #expect(all.lines[1].cells == ["11,40", "14,00", "17,25"] && all.lines[3].cells == ["55,70", "57,50", "60,85"])
    #expect(all.lines.map(\.isTotal) == [false, false, false, true] && all.lines.map(\.legend) == [2, 1, 0, nil])

    // The total is a choice.
    #expect(try table(stack(table: true)).lines.count == 3 && table(stack(table: ["total": false])) == table(stack(table: true)))
    #expect(try ChartPlan(stack(table: false)) == ChartPlan({ var r = stack(); r.dataTable = nil; return r }()))

    // Bars have their rows beside them. The sum of one measure stands at the end.
    let beside = try table(columns(["North": 1200, "South": -20.5, "West": 0], ranked, table: ["total": true]))
    #expect(beside.isBeside && beside.lines[0].name == "million euros" && beside.lines[0].sum == "1179.5")
    #expect(Set(beside.lines[0].cells) == ["1200.0", "\u{2212}20.5", "0.0"])
}

@Test func measuresOfOneRowAreCompared() throws {
    func line(_ selector: String, _ name: String) throws -> [String] { try #require(try table(example(selector)).lines.first { $0.name == name }).cells }
    #expect(try line("indexed-series/bar/consecutive-period-change", "Change").prefix(3) == ["", "\u{2212}34", "+9"])
    #expect(try line("indexed-series/waterfall/waterfall-contributions", "Change").prefix(2) == ["", "+85"])
    #expect(try line("indexed-series/funnel/ordered-stage-funnel", "of first").prefix(2) == ["100.0\u{A0}%", "53.3\u{A0}%"])
    #expect(try line("keyed-measures/bullet/target-bullet", "Difference") == ["\u{2212}14", "+4", "\u{2212}2"])
    #expect(try line("sample-populations/estimate-interval/forest-effect-interval", "Interval").first == "[\u{2212}4.0; \u{2212}0.2]")
    #expect(try line("indexed-series/timeline/interval-timeline", "Start").first == "1694-11-21")
}

/// The catalogue knows `part` from the version after 1.4 on.
private let knowsParts = issue(ChartRequest(selector: "indexed-series/waterfall/waterfall-contributions", data: [["step": "a", "kind": "total", "part": "X", "value": 1]], context: ["unit": "items"])) == "accepted"

@Test(.enabled(if: knowsParts)) func theStepsOfAWaterfallShowTheirParts() throws {
    func row(_ step: String, _ kind: String, _ part: String?, _ value: Double?) -> JSONValue {
        var out: [String: JSONValue] = ["step": .string(step), "kind": .string(kind)]
        if let part { out["part"] = .string(part) }
        if let value { out["value"] = .number(value) }
        return .object(out)
    }
    var request = try example("indexed-series/waterfall/waterfall-contributions")
    request.data = [row("Start", "total", "A", 100), row("Start", "total", "B", 50), row("New", "change", "A", 20.5), row("New", "change", "B", 10),
                    row("Lost", "change", "B", -30), row("End", "total", nil, nil)]
    let plan = try ChartPlan(request), table = try #require(plan.dataTable)
    #expect(table.lines.map(\.name) == ["B", "A", "Level"])
    #expect(table.lines.map(\.cells) == [["50.0", "10.0", "\u{2212}30.0", ""], ["100.0", "20.5", "", ""], ["150.0", "180.5", "150.5", "150.5"]])
    #expect(table.lines[0].legend.map { plan.legend[$0].label } == "B")
    // Only the total of all parts is no line of the table.
    #expect(plan.legendBesideTable(plan.legend).map(\.label) == ["Total"])
}

@Test func aLineAtAValueAndALongNameLeaveTheTableAlone() throws {
    let target: JSONValue = [["kind": "valueLine", "at": 90, "label": "Target"]]
    let (columns, frame, transform, _) = try drawn(columns(["A": 40, "B": 60, "C": 50], annotations: target))
    #expect(columns.table != nil && columns.panel.x.hidden)
    let drawing = try #require(ValueLineLayout.drawings(columns, in: transform, measure: measure).first)
    #expect(drawing.label.y >= frame.y - 1 && drawing.label.y + drawing.label.height <= frame.y + frame.height + 1)
    // The names stand in the head of the table, so nothing explains them below.
    let fields = try drawn(example("keyed-measures/marimekko/marimekko"), width: 380).panel
    #expect(fields.table == nil || (fields.footnote == nil && fields.lines.isEmpty))
}

@Test func aMissingValueIsNoZero() throws {
    let data: [JSONValue] = [["series": "A", "x": 2015, "y": 4], ["series": "A", "x": 2020, "y": 5.5], ["series": "A", "x": 2025, "y": 6], ["series": "B", "x": 2015, "y": 1], ["series": "B", "x": 2025, "y": 2]]
    let own = try table(ChartRequest(selector: lines, data: .array(data), context: ["seriesOrder": ["A", "B"], "xUnit": "year", "yUnit": "visits"], dataTable: true), .german)
    #expect(own.slots.map(\.name) == ["2015", "2020", "2025"] && own.lines[1].cells == ["1,0", "", "2,0"] && own.title == "year")
}

@Test func furtherColumnsFollowTheirBars() throws {
    let extra: JSONValue = ["columns": [["name": "Shops", "values": [14, 6, 11]], ["name": "Trend", "values": ["+6.1 %", .null, "\u{2212}2 %"]]]]
    let request = columns(["North": 10, "South": 40, "West": 20], ranked, table: extra), own = try table(request)
    let order = own.slots.map(\.name)
    #expect(own.lines.map(\.name) == ["million euros", "Shops", "Trend"])
    #expect(own.lines[1].cells == order.map { ["North": "14", "South": "6", "West": "11"][$0] ?? "" })
    #expect(own.lines[2].cells == order.map { ["North": "+6.1 %", "West": "\u{2212}2 %"][$0] ?? "" })
    // Assistive technology reads them too.
    let plan = try ChartPlan(request)
    #expect(plan.table.columns.suffix(2) == ["Shops", "Trend"] && plan.table.rows.allSatisfy { $0.count == plan.table.columns.count })

    // Several rows of one category have one value together.
    func parts(_ values: [JSONValue]) -> ChartRequest { stack(table: ["columns": [["name": "Staff", "values": .array(values)]]]) }
    #expect(try table(parts([1, 1, 1, 2, .null, 2, 3, 3, 3])).lines.last?.cells == ["1", "2", "3"])
    #expect(issue(parts([1, 1, 9, 2, 2, 2, 3, 3, 3])) == "duplicate /dataTable/columns/0/values/2")
}

@Test func aTableThatCannotBeMeantIsRefused() throws {
    func one(_ table: JSONValue, _ selector: String = column) -> String { issue(columns(["A": 1, "B": 2], selector, table: table)) }
    #expect(one("yes") == "schema /dataTable" && one(["totals": true]) == "schema /dataTable/totals" && one(["total": 1]) == "schema /dataTable/total")
    #expect(one(["columns": [["name": "A", "values": [1]]]]) == "incomplete /dataTable/columns/0/values")
    #expect(one(["columns": [["name": "A", "values": [1, true]]]]) == "schema /dataTable/columns/0/values/1")
    #expect(one(["columns": [["name": "A", "values": [1, 2]], ["name": "A", "values": [1, 2]]]]) == "duplicate /dataTable/columns/1/name")
    // An index has no sum. A distribution has no places that a table could share.
    #expect(try issue(example("indexed-series/index/relative-index-line", ["total": true])) == "unsupported /dataTable/total")
    #expect(try issue(example("sample-populations/histogram/empirical-cdf")) == "unsupported /dataTable")
    #expect(throws: ChartIssue.self) { _ = try ChartRequest(json: Data(#"{"selector": "a", "data": [], "context": {}, "table": true}"#.utf8)) }
    #expect(try ChartRequest(json: Data(#"{"selector": "a", "data": [], "context": {}, "dataTable": {"total": true}}"#.utf8)).dataTable == ["total": true])
}

// MARK: Places

/// Every number stands at its mark, and no text of the table touches another one or leaves the drawing.
@Test func everyTableIsAlignedAndClear() throws {
    for selector in DataTables.selectors.sorted() {
        for finish in [ChartFinish.refined, .plain] {
            let request = try example(selector), plan = try ChartPlan(request), own = try #require(plan.dataTable)
            let need = try #require(plan.tableFit(finish, width: 456, height: 246, measure: measure))
            #expect(need.neededWidth <= 620, "\(selector) needs \(need.neededWidth)")
            let (panel, frame, t, out) = try drawn(request, finish, width: need.neededWidth, height: need.neededHeight)
            for (a, b) in out.texts.indices.flatMap({ i in out.texts.indices.dropFirst(i + 1).map { (out.texts[i], out.texts[$0]) } }) {
                #expect(!a.frame.grown(-0.01).intersects(b.frame), "\(selector): \(a.text) and \(b.text)")
            }
            let whole = PlanRect(x: 0, y: 0, width: need.neededWidth, height: need.neededHeight).grown(0.5)
            #expect(out.texts.allSatisfy { whole.contains($0.frame) }, "\(selector)")
            #expect(out.texts.allSatisfy { !$0.frame.intersects(frame.grown(-0.01)) }, "\(selector)")
            for slot in own.slots {
                let place = try #require(own.isBeside ? t.y(slot.place) : t.x(slot.place))
                // The names below stand in the middle of their marks, the numbers beside in the same height.
                let near = out.texts.contains { own.isBeside ? abs($0.frame.y + $0.frame.height / 2 - place) < 0.01 : $0.alignment == .center && abs($0.frame.x + $0.frame.width / 2 - place) < 0.01 }
                #expect(near, "\(selector): \(slot.name)")
            }
            #expect(panel.panel.x.hidden || own.isBeside, "\(selector)")
        }
    }
}

@Test func theTableReplacesLegendAxisAndLabels() throws {
    let plan = try ChartPlan(stack()), (panel, _, _, out) = try drawn(stack())
    #expect(plan.legendBesideTable(plan.legend).isEmpty && out.swatches.map(\.legend) == [2, 1, 0])
    #expect(panel.values.isEmpty && panel.names.isEmpty && panel.panel.y.hidden && panel.caption == "million euros")
    // The name of the only measure is the name of the axis.
    #expect(try drawn(columns(["A": 1, "B": 2])).panel.caption == nil)
    // Shares are not in the table, so they stay in the picture.
    #expect(try !drawn(example("keyed-measures/marimekko/marimekko")).panel.values.isEmpty)
    // The colours of a sign are not in the table either.
    let waterfall = try ChartPlan(example("indexed-series/waterfall/waterfall-contributions"))
    #expect(waterfall.legendBesideTable(waterfall.legend).count == 3)
}

@Test func aMarkWithACutKeepsItsNumber() throws {
    let broken = try drawn(columns(["A": 420, "B": 310, "C": 48000], valueBreak: "auto")).panel
    #expect(broken.values.map(\.text) == ["48,000"])
    // Beside bars it already stands in the same row, and with or without a table it is there once.
    let bars = columns(["A": 48000, "B": 420, "C": 310], ranked, valueBreak: "auto"), row = try drawn(bars)
    #expect(row.panel.values.isEmpty && row.table.texts.filter { $0.text == "48,000" }.count == 1)
    #expect(row.panel.panel.valueBreak != nil)
    let arrow: JSONValue = [["kind": "change", "from": ["category": "A"], "to": ["category": "C"]]]
    let (panel, frame, t, _) = try drawn(columns(["A": 100, "B": 110, "C": 150], annotations: arrow))
    #expect(ChangeLayout.drawings(panel, in: t, measure: measure).allSatisfy { frame.grown(12).contains($0.badge) })
}

@Test func aTableWithoutRoomNamesTheSizeThatHasIt() throws {
    let request = ChartRequest(selector: column, data: .array((0..<24).map { ["category": .string("H\($0)"), "value": .number(Double($0) * 137.5)] }),
                               context: ["unit": "visits", "categoryOrder": .array((0..<24).map { .string("H\($0)") })], dataTable: true)
    let plan = try ChartPlan(request), fit = try #require(plan.tableFit(.refined, width: 456, height: 246, measure: measure))
    #expect(fit.room == nil && fit.neededWidth > 456)
    #expect(plan.finished(0, .refined, width: 456, height: 246, measure: measure) == { var r = request; r.dataTable = nil; return try? ChartPlan(r).finished(0, .refined, width: 456, height: 246, measure: measure) }())
    #expect(plan.tableFit(.refined, width: fit.neededWidth, height: fit.neededHeight, measure: measure)?.room != nil)
    // Rows beside bars need height.
    let bars = try ChartPlan({ var r = request; r.selector = ranked; return r }()), high = try #require(bars.tableFit(.refined, width: 456, height: 246, measure: measure))
    #expect(high.room == nil && high.neededWidth == 456 && high.neededHeight > 246 && bars.tableFit(.refined, width: 456, height: high.neededHeight, measure: measure)?.room != nil)
}
