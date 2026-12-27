// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
import Foundation
import Testing

private let column = "keyed-measures/bar/vertical-category-column", ranked = "keyed-measures/bar/horizontal-ranked-bar"
private let stacked = "keyed-measures/bar/stacked-absolute-column", grouped = "keyed-measures/bar/grouped-column"
private let waterfall = "indexed-series/waterfall/waterfall-contributions", line = "indexed-series/line/numeric-line"

private func measure(_ text: String, _ role: TextRole) -> (width: Double, height: Double) { (Double(text.count) * 6.5, 15) }

private func columns(_ values: KeyValuePairs<String, Double>, _ selector: String = column, unit: String = "items", annotations: JSONValue? = nil, valueBreak: JSONValue? = nil) -> ChartRequest {
    ChartRequest(selector: selector, data: .array(values.map { ["category": .string($0), "value": .number($1)] }),
                 context: ["unit": .string(unit), "categoryOrder": .array(values.map { .string($0.key) })], annotations: annotations, valueBreak: valueBreak)
}
private func parts(_ selector: String, _ values: [[Double]], annotations: JSONValue? = nil, valueBreak: JSONValue? = nil) -> ChartRequest {
    let names = ["2023", "2024", "2025"], segments = ["A", "B"]
    let data = zip(names, values).flatMap { name, own in zip(segments, own).map { ["category": .string(name), "segment": .string($0), "value": .number($1)] as JSONValue } }
    return ChartRequest(selector: selector, data: .array(data), context: ["unit": "items", "categoryOrder": .array(names.map { .string($0) }), "segmentOrder": ["A", "B"]],
                        annotations: annotations, valueBreak: valueBreak)
}
private func arrow(_ from: JSONValue, _ to: JSONValue, _ show: String = "percent", _ form: String = "angled", _ position: String = "above") -> JSONValue {
    ["kind": "change", "from": from, "to": to, "show": .string(show), "form": .string(form), "position": .string(position)]
}
private func named(_ name: String) -> JSONValue { ["category": .string(name)] }
private func text(_ request: ChartRequest, _ format: ChartNumberFormat = .posix) throws -> [String] { try ChartPlan(request, format: format).panels[0].changes?.map(\.text) ?? [] }
private func issue(_ request: ChartRequest) -> String {
    do { _ = try ChartPlan(request); return "accepted" } catch let issue as ChartIssue { return "\(issue.code.rawValue) \(issue.path)" } catch { return "\(error)" }
}
private func drawn(_ request: ChartRequest, _ finish: ChartFinish = .refined, width: Double = 460, height: Double = 300) throws -> (panel: FinishedPanel, transform: PlotTransform, arrows: [ChangeLayout.Drawing]) {
    let out = try ChartPlan(request).finished(0, finish, width: width, height: height, measure: measure)
    let t = PlotTransform(panel: out.panel, frame: PlanRect(x: 30, y: 20, width: width - 30, height: height - 50))
    return (out, t, ChangeLayout.drawings(out, in: t, measure: measure))
}

// MARK: The number

@Test func changesAreCalculatedFromTheData() throws {
    func one(_ a: Double, _ b: Double, _ show: String, unit: String = "items", names: (String, String) = ("2021", "2025"), _ format: ChartNumberFormat = .posix) throws -> String {
        try text(columns([names.0: a, names.1: b], unit: unit, annotations: [arrow(named(names.0), named(names.1), show)]), format)[0]
    }
    #expect(try one(100, 130, "percent") == "+30\u{A0}%")
    #expect(try one(130, 100, "percent") == "\u{2212}23\u{A0}%")
    #expect(try one(100, 104.3, "percent", .german) == "+4,3\u{A0}%")
    #expect(try one(100, 100, "percent") == "\u{B1}0\u{A0}%")
    #expect(try one(1_000_000, 1_000_010, "percent") == "<+0.01\u{A0}%")
    #expect(try one(100, 0, "percent") == "\u{2212}100\u{A0}%")
    #expect(try one(420, 48000, "absolute") == "+47,580")
    #expect(try one(0.1, 0.3, "absolute") == "+0.2")
    #expect(try one(100, 130, "both") == "+30 (+30\u{A0}%)")
    // 100 · 1.1⁴ = 146.41
    #expect(try one(100, 146.41, "annualGrowth") == "+10\u{A0}% p.a.")
    #expect(try one(100, 121, "annualGrowth", names: ("2023-07", "2025-07")) == "+10\u{A0}% p.a.")
    #expect(try one(12, 15, "absolute", unit: "%") == "+3\u{A0}pp")
}

@Test func aNumberThatWouldMeanNothingIsRefused() {
    func one(_ a: Double, _ b: Double, _ show: String, _ names: (String, String) = ("2021", "2025")) -> String {
        issue(columns([names.0: a, names.1: b], annotations: [arrow(named(names.0), named(names.1), show)]))
    }
    #expect(one(0, 5, "percent") == "range /annotations/0/show" && one(-4, 5, "both") == "range /annotations/0/show")
    #expect(one(4, -5, "annualGrowth") == "range /annotations/0/show")
    #expect(one(4, 5, "annualGrowth", ("North", "South")) == "range /annotations/0/show")
    #expect(one(4, 5, "annualGrowth", ("2025", "2021")) == "order /annotations/0/to")
    #expect(one(-4, 5, "absolute") == "accepted")
}

@Test func anEndIsExactlyOneMark() throws {
    let values = [[40.0, 20], [50, 30], [70, 40]]
    func ends(_ selector: String, _ from: JSONValue, _ to: JSONValue, _ position: String = "above") -> ChartRequest { parts(selector, values, annotations: [arrow(from, to, "percent", "angled", position)]) }
    // A stack counts as a whole, or by one of its segments.
    #expect(try text(ends(stacked, named("2023"), named("2025"))) == ["+83\u{A0}%"])
    #expect(try text(ends(stacked, ["category": "2023", "segment": "B"], ["category": "2025", "segment": "B"], "middle")) == ["+100\u{A0}%"])
    #expect(issue(ends(grouped, named("2023"), named("2025"))) == "reference /annotations/0/from")
    #expect(issue(ends(stacked, named("2023"), named("2026"))) == "reference /annotations/0/to")
    #expect(issue(ends(stacked, named("2023"), named("2023"))) == "reference /annotations/0/to")
    #expect(issue(ends(stacked, ["row": 0], named("2025"))) == "schema /annotations/0/from/row")
    #expect(issue(ends(stacked, ["segment": "A"], named("2025"))) == "schema /annotations/0/from")
    // A step of a waterfall stands for the level that it leads to.
    let steps = ChartRequest(selector: waterfall, data: [["step": "a", "kind": "total", "value": 100], ["step": "b", "kind": "change", "value": 50], ["step": "c", "kind": "total"]],
                             context: ["unit": "items"], annotations: [arrow(["step": "a"], ["step": "c"]), arrow(["step": "a"], ["step": "b"], "absolute")])
    #expect(try text(steps) == ["+50\u{A0}%", "+50"])
    let points = ChartRequest(selector: line, data: [["x": 2020, "y": 10], ["x": 2021, "y": 12], ["x": 2022, "y": 14.4]], context: ["xUnit": "year", "yUnit": "items"],
                              annotations: [arrow(["x": 2020], ["x": 2022], "annualGrowth", "straight", "middle")])
    #expect(try text(points) == ["+20\u{A0}% p.a."])
}

@Test func wrongAnnotationsAreRefused() throws {
    let a = named("A"), b = named("B")
    func one(_ annotation: JSONValue) -> String { issue(columns(["A": 1, "B": 2], annotations: [annotation])) }
    #expect(one(["kind": "note", "from": a, "to": b]) == "schema /annotations/0/kind")
    #expect(one(["kind": "change", "from": a, "to": b, "text": "+99 %"]) == "schema /annotations/0/text")
    #expect(one(["kind": "change", "from": a, "to": b, "form": "curved"]) == "schema /annotations/0/form")
    #expect(one(["kind": "change", "from": a]) == "schema /annotations/0/to")
    #expect(one(["kind": "change", "from": a, "to": b]) == "accepted")
    var pie = try ChartRequest.example("keyed-measures/composition/radial-part-to-whole")
    pie.annotations = [arrow(a, b)]
    #expect(issue(pie) == "unsupported /annotations")
    (pie.annotations, pie.valueBreak) = (nil, "auto")
    #expect(issue(pie) == "unsupported /valueBreak")
}

@Test func aRequestCarriesArrowsAndBreak() throws {
    let request = columns(["A": 1, "B": 2], annotations: [arrow(named("A"), named("B"))], valueBreak: "auto")
    #expect(try ChartRequest(json: JSONEncoder().encode(request)) == request)
    let plan = try ChartPlan(request)
    #expect(plan.summary.contains("From A to B: +100\u{A0}%."))
    #expect(try JSONDecoder().decode(ChartPlan.self, from: Data(plan.debugJSON().utf8)) == plan)
    // A plan without them has the same text as before.
    #expect(try !ChartPlan(columns(["A": 1, "B": 2])).debugJSON().contains("changes"))
}

// MARK: The arrow

@Test func arrowsStayInThePlotAndClearOfTheMarks() throws {
    let values: KeyValuePairs = ["2021": 100.0, "2022": 112, "2023": 131, "2024": 118, "2025": 156]
    let pairs = [("2021", "2025"), ("2021", "2022"), ("2022", "2023"), ("2024", "2025")]
    for selector in [column, ranked] {
        for form in ["angled", "straight"] {
            for finish in [ChartFinish.refined, .plain] {
                let (panel, t, arrows) = try drawn(columns(values, selector, annotations: .array(pairs.map { arrow(named($0.0), named($0.1), "percent", form) })), finish)
                #expect(arrows.count == 4)
                for (i, arrow) in arrows.enumerated() {
                    #expect(t.frame.grown(1).contains(arrow.badge), "\(selector) \(form) \(i)")
                    for other in arrows[(i + 1)...] { #expect(!arrow.badge.intersects(other.badge), "\(selector) \(form) \(i)") }
                    for end in panel.values {
                        guard let p = t.point(end.x, end.y) else { continue }
                        let size = measure(end.text, .axisLabel)
                        let box = selector == column ? PlanRect(x: p.x - size.width / 2, y: p.y - 3 - size.height, width: size.width, height: size.height)
                            : PlanRect(x: p.x + 6, y: p.y - size.height / 2, width: size.width, height: size.height)
                        #expect(!arrow.badge.intersects(box), "\(selector) \(form) \(i) \(end.text)")
                    }
                }
            }
        }
    }
}

@Test func anAngledArrowRunsAlongTheAxes() throws {
    let request = columns(["A": 100, "B": 150, "C": 120], annotations: [arrow(named("A"), named("C"))])
    let (_, t, arrows) = try drawn(request), path = arrows[0].line
    #expect(path.count == 4)
    #expect(path[0].x == path[1].x && path[1].y == path[2].y && path[2].x == path[3].x)
    #expect(abs(path[0].x - (t.x(.category("A")) ?? 0)) < 0.01 && abs(path[3].x - (t.x(.category("C")) ?? 0)) < 0.01)
    // Above the middle column, which is the highest.
    #expect(path[1].y < t.y(.number(150)) ?? 0)
}

@Test func anArrowThroughTheMiddleJoinsTheMiddles() throws {
    let request = columns(["A": 100, "B": 150, "C": 120], annotations: [arrow(named("A"), named("C"), "percent", "straight", "middle")])
    let (panel, t, arrows) = try drawn(request)
    let start = try #require(t.point(.category("A"), .number(50))), end = try #require(t.point(.category("C"), .number(60)))
    #expect(abs(arrows[0].line[0].x - start.x) < 0.01 && abs(arrows[0].line[0].y - start.y) < 0.01)
    #expect(abs(arrows[0].head[0].x - end.x) < 0.01 && abs(arrows[0].head[0].y - end.y) < 0.01)
    // It needs no room.
    #expect(try panel.panel.y.scale == drawn(columns(["A": 100, "B": 150, "C": 120])).panel.panel.y.scale)
}

// MARK: The break

private let outlier: KeyValuePairs = ["A": 420.0, "B": 310, "C": 48000, "D": 560]

@Test func aBreakKeepsOneScaleOnBothSides() throws {
    let plan = try ChartPlan(columns(outlier, valueBreak: ["from": 1000, "to": 47800])), panel = plan.panels[0], axis = try #require(panel.valueBreak)
    guard case .bars(let bars, _) = panel.layers[0] else { Issue.record("no bars"); return }
    #expect(bars.map(\.start) == [0, 0, 0, 0] && bars[0].end == 420 && bars[1].end == 310)
    #expect(abs(bars[2].end - (1000 + axis.gap + 200)) < 1e-6)
    for value in [0, 310, 1000, 47800, 47900.5, 48000, -5] { #expect(axis.value(axis.place(value)) == value) }
    let steps = panel.y.ticks.map { axis.value($0.value) }
    #expect(steps.first == 0 && steps.contains(500) && steps.contains(48000))
    #expect(panel.y.ticks.contains { $0.label == "48000" })
    #expect(plan.table.rows[2] == ["C", "48000"] && plan.items[2].value.contains("48000"))
    #expect(plan.summary.contains("leaves out the stretch from 1000 to 47800"))
}

@Test func aBreakBelowZeroMirrorsOneAbove() throws {
    let axis = try #require(ChartPlan(columns(["A": -20, "B": 30, "C": -900], valueBreak: ["from": -880, "to": -40])).panels[0].valueBreak)
    #expect(axis.place(-20) == -20 && axis.place(30) == 30)
    #expect(abs(axis.place(-900) - (-40 - axis.gap - 20)) < 1e-9 && axis.value(axis.place(-900)) == -900)
}

@Test func onlyAnHonestBreakIsDrawn() {
    func one(_ from: Double, _ to: Double) -> String { issue(columns(outlier, valueBreak: ["from": .number(from), "to": .number(to)])) }
    #expect(one(1000, 47800) == "accepted")
    #expect(one(500, 47800) == "range /valueBreak" && one(1000, 48000) == "range /valueBreak")
    #expect(one(49000, 50000) == "range /valueBreak")
    #expect(one(0, 200) == "range /valueBreak/from" && one(-10, 300) == "range /valueBreak/from")
    #expect(one(300, 200) == "order /valueBreak/to")
    #expect(issue(columns(outlier, valueBreak: true)) == "schema /valueBreak")
    #expect(issue(columns(outlier, valueBreak: ["from": 1000])) == "schema /valueBreak/to")
}

@Test func automaticFindsTheGapOrLeavesTheAxisWhole() throws {
    let axis = try #require(ChartPlan(columns(outlier, valueBreak: "auto")).panels[0].valueBreak)
    #expect(axis.from > 560 && axis.to < 48000)
    let close = try ChartPlan(columns(["A": 100, "B": 130, "C": 156], valueBreak: "auto"))
    #expect(close.panels[0].valueBreak == nil && close.diagnostics.contains { $0.message.contains("wide enough") })
    // Without the property nothing is ever cut.
    #expect(try ChartPlan(columns(outlier)).panels[0].valueBreak == nil)
}

@Test func aCutMarkAlwaysHasItsValueAndSign() throws {
    for selector in [column, ranked] {
        for finish in [ChartFinish.refined, .plain] {
            for height in [300.0, 70] {
                let (panel, t, _) = try drawn(columns(outlier, selector, valueBreak: "auto"), finish, height: height)
                #expect(panel.values.contains { $0.text == "48,000" }, "\(selector) \(height)")
                #expect(BreakLayout.signs(panel.panel, in: t).count { !$0.isOnAxis } == 1)
            }
        }
    }
    // In a stack both the segment and the total are written.
    let stack = try drawn(parts(stacked, [[40, 20], [2400, 30], [70, 40]], valueBreak: "auto")).panel
    #expect(stack.values.contains { $0.text == "2400" && $0.side == .center } && stack.values.contains { $0.text == "2430" && $0.side == .above })
}

@Test func arrowsAndBreakGoTogether() throws {
    let request = columns(outlier, annotations: [arrow(named("A"), named("C"), "absolute")], valueBreak: "auto")
    let (panel, t, arrows) = try drawn(request)
    #expect(arrows[0].change.text == "+47,580" && t.frame.grown(1).contains(arrows[0].badge))
    #expect(arrows[0].head[0].y < t.y(.number(try #require(panel.panel.valueBreak).place(48000))) ?? 0)
}

// MARK: Lines at a value

private func lineAt(_ at: JSONValue, _ label: String? = nil, of: JSONValue? = nil) -> JSONValue {
    var members: [String: JSONValue] = ["kind": "valueLine", "at": at]
    members["label"] = label.map { .string($0) }
    members["of"] = of
    return .object(members)
}
private func lines(_ request: ChartRequest, _ format: ChartNumberFormat = .posix) throws -> [ValueLine] { try ChartPlan(request, format: format).panels[0].valueLines ?? [] }

@Test func aLineStandsAtAMeanAMedianOrANumber() throws {
    let values: KeyValuePairs = ["a": 100.0, "b": 112, "c": 131, "d": 118, "e": 156]
    let read = try lines(columns(values, annotations: [lineAt("mean"), lineAt("median"), lineAt(180, "Target"), lineAt(90)]))
    #expect(read.map(\.value) == [123.4, 118, 180, 90])
    #expect(read.map(\.text) == ["\u{D8} 123.4", "Median 118", "Target 180", "90"])
    // One decimal more than the data, in the format of the reader.
    #expect(try lines(columns(["a": 1, "b": 1, "c": 2], annotations: [lineAt("mean")]), .german)[0].text == "\u{D8} 1,3")
    #expect(try lines(columns(["a": 1, "b": 2, "c": 3, "d": 9], annotations: [lineAt("median")]))[0].value == 2.5)
    // The axis reaches the line, and the summary names it.
    let plan = try ChartPlan(columns(values, annotations: [lineAt(1000, "Target"), lineAt(-50)]))
    guard case .number(let low, let high) = plan.panels[0].y.scale else { Issue.record("no scale"); return }
    #expect(low <= -50 && high >= 1000)
    #expect(plan.summary.contains("A line marks Target 1,000.") || plan.summary.contains("A line marks Target 1000."), "\(plan.summary)")
}

@Test func aMeanCountsWholeStacksAndOnePartOfGroups() throws {
    let values = [[40.0, 20], [50, 30], [70, 40]]
    #expect(abs(try lines(parts(stacked, values, annotations: [lineAt("mean")]))[0].value - 250.0 / 3) < 1e-9)
    #expect(try lines(parts(grouped, values, annotations: [lineAt("mean", of: ["segment": "B"])]))[0].value == 30)
    #expect(try lines(parts(grouped, values, annotations: [lineAt("median")]))[0].value == 40)
    #expect(issue(parts(stacked, values, annotations: [lineAt("mean", of: ["segment": "B"])])) == "unsupported /annotations/0/of")
    #expect(issue(parts(grouped, values, annotations: [lineAt("mean", of: ["segment": "C"])])) == "reference /annotations/0/of/segment")
    #expect(issue(parts(grouped, values, annotations: [lineAt(5, of: ["segment": "B"])])) == "schema /annotations/0/of")
}

@Test func aLineThatWouldMeanNothingIsRefused() {
    let steps = ChartRequest(selector: waterfall, data: [["step": "a", "kind": "total", "value": 100], ["step": "b", "kind": "change", "value": 50], ["step": "c", "kind": "total"]],
                             context: ["unit": "items"], annotations: [lineAt("mean")])
    #expect(issue(steps) == "unsupported /annotations/0/at")
    func one(_ line: JSONValue) -> String { issue(columns(["a": 1, "b": 2], annotations: [line])) }
    #expect(one(lineAt("mode")) == "schema /annotations/0/at" && one(["kind": "valueLine"]) == "schema /annotations/0/at")
    #expect(one(lineAt(1, " ")) == "schema /annotations/0/label" && one(lineAt(1, "a\nb")) == "schema /annotations/0/label")
    #expect(one(["kind": "valueLine", "at": 1, "show": "percent"]) == "schema /annotations/0/show")
}

@Test func aLineKeepsItsPlaceOnABrokenAxis() throws {
    let outlier: KeyValuePairs = ["a": 420.0, "b": 310, "c": 48000, "d": 560]
    let panel = try ChartPlan(columns(outlier, annotations: [lineAt("median"), lineAt(50000)], valueBreak: "auto")).panels[0]
    let axis = try #require(panel.valueBreak)
    #expect(panel.valueLines?.map { axis.value($0.value) } == [490, 50000])
    #expect(issue(columns(outlier, annotations: [lineAt(5000)], valueBreak: ["from": 1000, "to": 40000])) == "range /valueBreak")
}

/// The name of a line lies in the plot, on no number and no other name, and no line strikes a number through.
@Test(arguments: [column, ranked], [ChartFinish.refined, .plain])
func aLineAndItsNameKeepClearOfNumbers(selector: String, finish: ChartFinish) throws {
    let values: KeyValuePairs = ["a": 100.0, "b": 112, "c": 131, "d": 118, "e": 156]
    let out = try ChartPlan(columns(values, selector, annotations: [lineAt("mean"), lineAt("median"), lineAt(180, "Target"), arrow(named("a"), named("e"))])).finished(0, finish, width: 460, height: 300, measure: measure)
    let t = PlotTransform(panel: out.panel, frame: PlanRect(x: 30, y: 20, width: 430, height: 250)), drawings = ValueLineLayout.drawings(out, in: t, measure: measure)
    #expect(drawings.count == 3 && drawings.allSatisfy { !$0.pieces.isEmpty })
    let badges = ChangeLayout.drawings(out, in: t, measure: measure).map(\.badge)
    for (i, one) in drawings.enumerated() {
        #expect(one.label.x >= t.frame.x - 2 && one.label.maxX <= t.frame.maxX + 2 && one.label.y >= t.frame.y - 2 && one.label.maxY <= t.frame.maxY + 2, "\(one)")
        #expect(!(badges + drawings[..<i].map(\.label)).contains { $0.intersects(one.label) }, "\(one)")
    }
}

/// The ground under a name would cut a notch into a column that it touches.
@Test(arguments: [ChartFinish.refined, .plain]) func theNameOfALineKeepsClearOfTheColumns(finish: ChartFinish) throws {
    let values: KeyValuePairs = ["2021": 100.0, "2022": 112, "2023": 131, "2024": 118, "2025": 156]
    // Faces differ in width, and a narrow name once stood in a gap that was still too small for its ground.
    for width in stride(from: 4.5, through: 7.5, by: 0.25) {
        func narrow(_ text: String, _ role: TextRole) -> (width: Double, height: Double) { (Double(text.count) * width, 15) }
        let out = try ChartPlan(columns(values, annotations: [lineAt("mean"), lineAt(180, "Target")])).finished(0, finish, width: 480, height: 300, measure: narrow)
        let t = PlotTransform(panel: out.panel, frame: PlanRect(x: 30, y: 20, width: 450, height: 250))
        let marks = ValueLineLayout.marks(out.panel, t, horizontal: false)
        #expect(marks.count == 5)
        for one in ValueLineLayout.drawings(out, in: t, measure: narrow) { #expect(!marks.contains { $0.intersects(one.label.grown(3)) }, "\(width) \(one)") }
    }
}

@Test(arguments: [ChartFinish.refined, .plain]) func theBadgeOfAnArrowThroughAStackLeavesItsNumbers(finish: ChartFinish) throws {
    let change = arrow(["category": "2023", "segment": "B"], ["category": "2025", "segment": "B"], "percent", "straight", "middle")
    let request = parts(stacked, [[40, 30], [2400, 28], [70, 33]], annotations: [change], valueBreak: "auto")
    let out = try ChartPlan(request).finished(0, finish, width: 480, height: 300, measure: measure)
    let t = PlotTransform(panel: out.panel, frame: PlanRect(x: 30, y: 50, width: 450, height: 220))
    let numbers = ValueLineLayout.numbers(out, t, measure: measure), arrows = ChangeLayout.drawings(out, in: t, measure: measure)
    #expect(!numbers.isEmpty && arrows.count == 1)
    for arrow in arrows { #expect(!numbers.contains { $0.intersects(arrow.badge) }, "\(arrow.badge) \(numbers)") }
}

// MARK: Steps with several parts

/// The catalogue knows `part` from the version after 1.3 on.
private let knowsParts: Bool = {
    let request = steps([("a", "total", "X", 1)])
    return issue(request) == "accepted"
}()
private func steps(_ rows: [(step: String, kind: String, part: String?, value: Double?)], annotations: JSONValue? = nil, valueBreak: JSONValue? = nil) -> ChartRequest {
    ChartRequest(selector: waterfall, data: .array(rows.map { row in
        var members: [String: JSONValue] = ["step": .string(row.step), "kind": .string(row.kind)]
        members["part"] = row.part.map { .string($0) }
        members["value"] = row.value.map { .number($0) }
        return .object(members)
    }), context: ["unit": "items"], annotations: annotations, valueBreak: valueBreak)
}
private let gains: [(step: String, kind: String, part: String?, value: Double?)] = [("2024", "total", "A", 60), ("2024", "total", "B", 40), ("New", "change", "A", 25), ("New", "change", "B", 15), ("Lost", "change", "B", -20)]

@Test(.enabled(if: knowsParts)) func aStepIsStackedFromItsParts() throws {
    let plan = try ChartPlan(steps(gains + [("2025", "total", "A", nil), ("2025", "total", "B", nil)]))
    let bars = plan.panels[0].layers.flatMap { if case .bars(let bars, _) = $0 { bars } else { [Layer.Bar]() } }
    #expect(bars.map { [$0.start, $0.end] } == [[0, 60], [60, 100], [100, 125], [125, 140], [120, 140], [0, 85], [85, 120]])
    #expect(bars.map(\.paint.role) == [0, 1, 0, 1, 1, 0, 1].map { .categorical($0) })
    #expect(plan.legend.map(\.label) == ["A", "B"])
    let labels = plan.panels[0].layers.flatMap { if case .labels(let labels) = $0 { labels } else { [Layer.Label]() } }
    #expect(labels.filter { $0.anchor == .above }.map(\.text) == ["100", "+40", "120"])
    // One total for all parts has a colour of its own.
    let whole = try ChartPlan(steps(gains + [("2025", "total", nil, nil)]))
    #expect(whole.legend.map(\.label) == ["A", "B", "Total"] && whole.legend[2].paint.role == .muted)
}

/// The highest step had its sum left out, because the axis ended just above it.
@Test(.enabled(if: knowsParts), arguments: [ChartFinish.refined, .plain]) func theSumOfTheHighestStepHasRoom(finish: ChartFinish) throws {
    let plan = try ChartPlan(steps(gains + [("2025", "total", "A", nil), ("2025", "total", "B", nil)]))
    let single = try ChartPlan(ChartRequest.example(waterfall))
    #expect(plan.makesRoom(0) && !single.makesRoom(0))
    // Without a size nothing can be measured, and the axis stays.
    #expect(plan.finished(0, finish, width: 0, height: 0) { _, _ in (0, 0) }.panel.y.scale == plan.panels[0].y.scale)
    for height in [180.0, 240, 300] {
        let out = plan.finished(0, finish, width: 480, height: height, measure: measure)
        let frame = PlanRect(x: 30, y: 20, width: 450, height: height - 4 * measure("0", .axisLabel).height)
        let labels = out.panel.layers.flatMap { if case .labels(let labels) = $0 { labels } else { [Layer.Label]() } }
        let t = PlotTransform(panel: out.panel, frame: frame), lines = LabelLayout.lines(of: out.panel, in: t)
        let result = LabelLayout.place(labels.filter { $0.anchor == .above }, in: t, bounds: frame, lines: lines) { measure($0.text, $0.role) }
        // A number without room may move to another side, where it lies on a column.
        for one in result.placed { #expect(one.frame.maxY <= t.y(one.label.y) ?? 0, "\(height) \(one)") }
        #expect(result.omitted.isEmpty && result.placed.map(\.label.text) == ["100", "+40", "120"], "\(height) \(out.panel.y.scale)")
    }
}

@Test(.enabled(if: knowsParts)) func arrowsAndBreaksKnowTheWholeStep() throws {
    let rows = gains + [("2025", "total", nil, nil)]
    #expect(try text(steps(rows, annotations: [arrow(["step": "2024"], ["step": "2025"], "both"), arrow(["step": "New"], ["step": "Lost"], "absolute")])) == ["+20 (+20\u{A0}%)", "\u{2212}20"])
    let cut = try ChartPlan(steps(rows, valueBreak: ["from": 5, "to": 55])).panels[0]
    #expect(cut.valueBreak != nil)
}

@Test(.enabled(if: knowsParts)) func partsThatDoNotAddUpAreRefused() {
    #expect(issue(steps([("a", "total", "X", 5), ("b", "change", "X", 5), ("b", "change", "Y", -2)])) == "range /data/2/value")
    #expect(issue(steps([("a", "total", "X", 5), ("b", "change", "Y", 5), ("c", "total", "X", nil)])) == "sum /data/2/part")
    #expect(issue(steps([("a", "total", "X", 5), ("b", "change", nil, 5)])) == "incomplete /data/1/part")
    #expect(issue(steps([("a", "total", "X", 5), ("b", "change", "X", 5), ("a", "total", "Y", 5)])) == "order /data/2/step")
    #expect(issue(steps([("a", "total", "X", 5), ("b", "change", "X", -9), ("c", "total", "X", nil)])) == "range /data/2/part")
    #expect(issue(steps([("a", "total", "X", 5), ("a", "total", "X", 5)])) == "duplicate /data/1/part")
}

@Test func anArrowBetweenPiecesOfStacksStaysInThem() throws {
    let values = [[40.0, 20], [50, 30], [70, 40]], from: JSONValue = ["category": "2023", "segment": "B"], to: JSONValue = ["category": "2025", "segment": "B"]
    #expect(try ChartPlan(parts(stacked, values, annotations: [["kind": "change", "from": from, "to": to]])).panels[0].changes?.map(\.position) == [.middle])
    #expect(issue(parts(stacked, values, annotations: [arrow(from, to)])) == "unsupported /annotations/0/position")
    #expect(issue(parts(grouped, values, annotations: [arrow(from, to)])) == "accepted")
}

/// A scene resolves its colours before it draws, so the plan has to name those of the numbers in cut pieces.
@Test func aCutStackNamesTheColoursOfItsNumbers() throws {
    let request = parts(stacked, [[40, 20], [2400, 30], [70, 40]], valueBreak: "auto"), plan = try ChartPlan(request)
    for finish in [ChartFinish.plain, .refined] {
        for value in plan.finished(0, finish, width: 460, height: 300, measure: measure).values where value.side == .center { #expect(plan.colorRoles.contains(value.role)) }
    }
}

// MARK: Which charts take them

/// Every other profile says that it takes none, so nothing that a request asks for is dropped without a word.
@Test func everyProfileTakesOrRefusesEachAddition() throws {
    var taken = ["annotations": 0, "valueBreak": 0, "dataTable": 0]
    for profile in try ChartProfile.catalog() {
        let example = try ChartContract.contract(for: profile.id).example
        func request(_ annotations: JSONValue? = nil, _ valueBreak: JSONValue? = nil, _ dataTable: JSONValue? = nil) -> ChartRequest {
            ChartRequest(selector: profile.id, data: example.data, context: example.context, parameters: example.parameters, annotations: annotations, valueBreak: valueBreak, dataTable: dataTable)
        }
        for (name, own, takes) in [("annotations", request([lineAt(1)]), Annotations.selectors.contains(profile.id)), ("valueBreak", request(nil, "auto"), ValueBreaks.selectors.contains(profile.id)),
                                   ("dataTable", request(nil, nil, true), DataTables.selectors.contains(profile.id))] {
            #expect(issue(own) == (takes ? "accepted" : "unsupported /\(name)"), "\(profile.id)")
            taken[name, default: 0] += takes ? 1 : 0
        }
    }
    #expect(taken == ["annotations": 10, "valueBreak": 8, "dataTable": 38])
}

/// Arrow, break and table together, on the examples of the contracts: the badge stays in the plot and covers no number.
@Test(arguments: Annotations.selectors.sorted()) func anArrowGoesWithBreakAndTable(selector: String) throws {
    let example = try ChartContract.contract(for: selector).example, rows = try #require(example.data.arrayValue)
    func end(_ row: JSONValue?) -> JSONValue {
        .object((row?.objectValue ?? [:]).filter { ["category", "segment", "component", "period", "start", "step", "x", "series"].contains($0.key) })
    }
    var tried = 0
    for position in ["above", "middle"] {
        for form in ["angled", "straight"] {
            for cut in [Optional<JSONValue>.none, .some("auto")] where cut == nil || ValueBreaks.selectors.contains(selector) {
                for table in [Optional<JSONValue>.none, .some(true)] where table == nil || DataTables.selectors.contains(selector) {
                    // Pieces of a stack take only arrows through their middle.
                    if position == "above", ["segment", "component"].contains(where: { rows[0][$0] != nil }), selector.contains("stacked") { continue }
                    let request = ChartRequest(selector: selector, data: example.data, context: example.context, parameters: example.parameters,
                                               annotations: [arrow(end(rows.first), end(rows.last), "absolute", form, position)], valueBreak: cut, dataTable: table)
                    let plan = try ChartPlan(request)
                    for finish in [ChartFinish.refined, .plain] {
                        let out = plan.finished(0, finish, width: 600, height: 360, measure: measure)
                        let frame = out.tableRoom.map { PlanRect(x: $0.leading, y: $0.top + 16, width: 600 - $0.leading - $0.trailing, height: 360 - $0.top - $0.bottom - 16 - (out.panel.x.hidden ? 0 : 19)) }
                            ?? PlanRect(x: 40, y: 20, width: 560, height: 310)
                        let t = PlotTransform(panel: out.panel, frame: frame), numbers = ValueLineLayout.numbers(out, t, measure: measure)
                        let drawings = ChangeLayout.drawings(out, in: t, measure: measure)
                        #expect(drawings.count == 1)
                        for drawing in drawings {
                            let what = "\(form) \(position) break \(cut != nil) table \(table != nil)"
                            #expect(frame.grown(1).contains(drawing.badge), "\(what)")
                            #expect(!numbers.contains { $0.grown(-1).intersects(drawing.badge) }, "\(what)")
                            tried += 1
                        }
                    }
                }
            }
        }
    }
    #expect(tried >= 8)
}
