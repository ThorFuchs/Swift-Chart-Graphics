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
    func ends(_ selector: String, _ from: JSONValue, _ to: JSONValue) -> ChartRequest { parts(selector, values, annotations: [arrow(from, to)]) }
    // A stack counts as a whole, or by one of its segments.
    #expect(try text(ends(stacked, named("2023"), named("2025"))) == ["+83\u{A0}%"])
    #expect(try text(ends(stacked, ["category": "2023", "segment": "B"], ["category": "2025", "segment": "B"])) == ["+100\u{A0}%"])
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
