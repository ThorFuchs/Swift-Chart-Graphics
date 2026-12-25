// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import Foundation
import Testing

private func plan(_ selector: String) throws -> ChartPlan {
    let example = try ChartContract.contract(for: selector).example
    return try ChartPlan(ChartRequest(selector: selector, data: example.data, context: example.context, parameters: example.parameters))
}
private func finished(_ plan: ChartPlan, _ finish: ChartFinish = .refined, width: Double = 600, height: Double = 350) -> FinishedPanel {
    plan.finished(0, finish, width: width, height: height) { text, _ in (Double(text.count) * 6.5, 15) }
}

private func wide(_ text: String, _ role: TextRole) -> (width: Double, height: Double) { (Double(text.count) * 6.5, 15) }

@Test func aPlainFinishChangesNothing() throws {
    for profile in try ChartProfile.catalog() {
        let plan = try plan(profile.id)
        for index in plan.panels.indices {
            let out = plan.finished(index, .plain, width: 600, height: 350) { _, _ in (10, 10) }
            #expect(out.panel == plan.panels[index] && out.values.isEmpty && out.names.isEmpty && out.caption == nil, "\(profile.id)")
        }
    }
}

@Test func valuesReplaceTheAxisOfBars() throws {
    let plan = try plan("keyed-measures/bar/horizontal-ranked-bar"), out = finished(plan)
    #expect(out.values.map(\.text).first == "412")
    #expect(out.values.count == 10 && out.values.allSatisfy { $0.side == .trailing })
    #expect(out.panel.x.hidden && !out.panel.x.grid && out.caption == "sold per week")
    // The longest bar and its value end with the plot.
    guard case .number(let low, let high) = out.panel.x.scale else { Issue.record("no numbers"); return }
    #expect(low == 0 && high > 412)
    // Ten rows of 15 points do not fit into 100.
    let low100 = finished(plan, height: 100)
    #expect(low100.values.isEmpty && low100.panel.x == plan.panels[0].x && low100.caption == nil)
    var never = ChartFinish.refined
    never.valueLabels = .never
    #expect(finished(plan, never).values.isEmpty)
}

@Test func valuesBelowZeroStandOnTheOtherSide() throws {
    let data: JSONValue = [["category": "A", "value": 12.4], ["category": "B", "value": 0], ["category": "C", "value": -7.9]]
    let request = ChartRequest(selector: "keyed-measures/bar/horizontal-ranked-bar", data: data, context: ["unit": "percent", "categoryOrder": ["A", "B", "C"]])
    let out = finished(try ChartPlan(request))
    #expect(out.values.map(\.text) == ["12.4", "0", "\u{2212}7.9"])
    #expect(out.values.map(\.side) == [.trailing, .trailing, .leading])
    guard case .number(let low, let high) = out.panel.x.scale else { Issue.record("no numbers"); return }
    #expect(low < -7.9 && high > 12.4)
}

@Test func aStackKeepsItsAxisAndGetsTotals() throws {
    let plan = try plan("keyed-measures/bar/stacked-absolute-column"), out = finished(plan)
    #expect(out.values.first?.text == "245" && out.values.count == 5)
    #expect(!out.panel.y.hidden && out.panel.y.ticks == plan.panels[0].y.ticks && out.caption == nil)
}

@Test func linesEndWithTheirNames() throws {
    let plan = try plan("indexed-series/line/numeric-multiseries-line"), out = finished(plan)
    #expect(plan.namesAtEnds(.refined, width: 600, measure: wide) == ["Recipes", "Travel", "Garden"] && plan.namesAtEnds(.plain, width: 600, measure: wide).isEmpty)
    #expect(out.names.map(\.text) == ["Recipes", "Travel", "Garden"])
    #expect(out.panel.x.ticks.map(\.label) == (1...12).map(String.init) && out.gridEnd == 12)
    for case .lines(let lines) in out.panel.layers { #expect(lines.allSatisfy { $0.stroke.dash.isEmpty && $0.stroke.width == 2.25 }) }
    // Only the last dot of every line is left.
    let dots = out.panel.layers.flatMap { layer -> [Layer.Point] in if case .points(let p) = layer { p } else { [] } }
    #expect(dots.count == 3 && dots.allSatisfy { $0.x == .number(12) })
    // Without colour the dashes have to tell the series apart.
    let keyed = plan.finished(0, .refined, width: 600, height: 350, keepsDashes: true) { text, _ in (Double(text.count) * 6.5, 15) }
    let dashes = keyed.panel.layers.flatMap { layer -> [Bool] in if case .lines(let l) = layer { l.map { !$0.stroke.dash.isEmpty } } else { [] } }
    #expect(dashes == [false, true, true])
    // A narrow drawing has no room beside the lines, so the legend stays.
    #expect(plan.namesAtEnds(.refined, width: 100) { _, _ in (60, 15) }.isEmpty)
}

@Test func marksStayOnTheirValues() throws {
    for profile in try ChartProfile.catalog() {
        let plan = try plan(profile.id)
        for index in plan.panels.indices {
            let out = plan.finished(index, .refined, width: 600, height: 350) { text, _ in (Double(text.count) * 6.5, 15) }.panel
            func bars(_ panel: Panel) -> [Layer.Bar] { panel.layers.flatMap { layer -> [Layer.Bar] in if case .bars(let b, _) = layer { b.map { var bar = $0; bar.paint.opacity = 1; return bar } } else { [] } } }
            func lines(_ panel: Panel) -> [[PlanPoint]] { panel.layers.flatMap { layer -> [[PlanPoint]] in if case .lines(let l) = layer { l.map(\.points) } else { [] } } }
            #expect(bars(out) == bars(plan.panels[index]) && lines(out) == lines(plan.panels[index]), "\(profile.id)")
            // Nothing that was inside the plot is outside now.
            for item in plan.items where item.panel == index {
                let t = PlotTransform(panel: out, frame: PlanRect(x: 0, y: 0, width: 100, height: 100)), before = PlotTransform(panel: plan.panels[index], frame: PlanRect(x: 0, y: 0, width: 100, height: 100))
                guard let p = t.point(item.x, item.y), let q = before.point(item.x, item.y), (0...100).contains(q.x), (0...100).contains(q.y) else { continue }
                #expect((-1e-6...100.000001).contains(p.x) && (-1e-6...100.000001).contains(p.y), "\(profile.id) \(item.label)")
            }
        }
    }
}

@Test func namesMoveApartAsLittleAsPossible() {
    #expect(LabelSpread.places([10, 50, 90], height: 15, low: 0, high: 100) == [10, 50, 90])
    #expect(LabelSpread.places([50, 50, 50], height: 10, low: 0, high: 100) == [40, 50, 60])
    #expect(LabelSpread.places([99, 98], height: 10, low: 0, high: 100) == [95, 85])
    #expect(LabelSpread.places([1, 2, 3], height: 40, low: 0, high: 100) == nil)
}

@Test func longTextBreaksIntoLines() {
    func width(_ text: String) -> Double { Double(text.count) }
    #expect(TextLines.broken("Road maintenance and lighting", width: 12, most: 4, measure: width) == ("Road\nmaintenance\nand lighting", true))
    #expect(TextLines.broken("Dampfschifffahrt", width: 8, most: 4, measure: width) == ("Dampfsc-\nhifffah-\nrt", true))
    #expect(TextLines.broken("one two three four", width: 5, most: 2, measure: width) == ("one\ntwo…", false))
}

@Test func thousandsAreGroupedFromFiveDigits() {
    #expect(ChartNumberFormat.posix.grouped("48200.5") == "48,200.5")
    #expect(ChartNumberFormat.posix.grouped("\u{2212}1234567") == "\u{2212}1,234,567")
    #expect(ChartNumberFormat.posix.grouped("2025") == "2025")
    #expect(ChartNumberFormat.german.grouped("48.200") == "48.200")
}

@Test func theRoundedScalesBringEightCategories() throws {
    let theme = try ChartTheme(profile: .rounded, context: .standard, scales: .rounded)
    let first = try ChartTheme(profile: .rounded, context: .standard).categorical(count: 3)
    let colors = try theme.categorical(count: 8)
    #expect(Array(colors.prefix(3)) == first)
    #expect(throws: ChartThemeError.self) { try theme.categorical(count: 9) }
    #expect(try theme.white(on: .categorical(0)) == ChartRGB(red: 1, green: 1, blue: 1))
}

@Test func aMedianOnTheEdgeOfItsBoxStaysVisible() throws {
    let values: [JSONValue] = [3, 4, 4, 5, 9].map { ["group": "Edge", "value": $0] } + [1, 2, 5, 8, 9].map { ["group": "Inside", "value": $0] }
    let request = ChartRequest(selector: "sample-populations/box/grouped-sample-boxplot", data: .array(values), context: ["unit": "days", "groupOrder": ["Edge", "Inside"], "quartileMethod": "linear-r7", "whiskerPolicy": "tukey-1.5-iqr"])
    let medians = finished(try ChartPlan(request)).panel.layers.flatMap { layer in
        if case .cells(let cells) = layer { cells.filter { $0.id.hasPrefix("median:") } } else { [Layer.Cell]() }
    }
    #expect(medians.map(\.paint.role) == [.label, .contrast(on: .area)])
}

/// The second forms keep their axes: their labels are not the numbers of the axis.
@Test func theFinishKeepsMirroredAndTurnedAxes() throws {
    for (selector, parameter, value) in [("indexed-series/bar/temporal-period-column", "mirrored", true), ("indexed-series/line/numeric-line", "orientation", "vertical"),
                                         ("keyed-measures/bar/grouped-column", "orientation", "horizontal"), ("sample-populations/histogram/overlapping-frequency-histogram", "mark", "lines")] as [(String, String, JSONValue)] {
        let example = try ChartContract.contract(for: selector).example
        var parameters = example.parameters.objectValue ?? [:]
        parameters[parameter] = value
        let plan = try ChartPlan(ChartRequest(selector: selector, data: example.data, context: example.context, parameters: .object(parameters)))
        let out = finished(plan)
        #expect(!out.values.contains { $0.text.hasPrefix("\u{2212}") }, "\(selector)")
        for (new, old) in [(out.panel.x, plan.panels[0].x), (out.panel.y, plan.panels[0].y)] {
            let labels = Dictionary(old.ticks.map { ($0.value, $0.label) }, uniquingKeysWith: { a, _ in a })
            #expect(new.ticks.allSatisfy { labels[$0.value] == nil || labels[$0.value] == $0.label.replacingOccurrences(of: ",", with: "") }, "\(selector)")
        }
    }
}

@Test func textOnFillsFollowsAStyleOfTheHost() throws {
    func rgb(_ r: Double, _ g: Double, _ b: Double) -> ChartRGB { ChartRGB(red: r, green: g, blue: b) }
    let label = rgb(0.23, 0.04, 0.27), pale = rgb(1, 0.95, 0.6), deep = rgb(0.76, 0.09, 0.36)
    let style = ChartStyle(background: rgb(1, 0.96, 0.84), label: label, accent: deep, palette: [deep, pale])
    let theme = try ChartTheme(profile: .rounded, context: .standard, scales: .rounded).styled(style)
    #expect(try theme.categorical(count: 2) == [deep, pale])
    #expect(try theme.white(on: .categorical(0)) == rgb(1, 1, 1))
    #expect(try theme.white(on: .categorical(1)) == label)
}

/// Panels that share a scale in the plan share it in every finish. The same length must not stand for two values.
@Test func panelsKeepTheirCommonScale() throws {
    for profile in try ChartProfile.catalog() {
        let plan = try plan(profile.id)
        guard plan.panels.count > 1 else { continue }
        for (width, height) in [(180.0, 260.0), (90, 260), (600, 60)] {
            let out = plan.panels.indices.map { plan.finished($0, .refined, width: width, height: height, measure: wide) }
            for i in out.indices { for k in out.indices where k > i {
                if plan.panels[i].x.scale == plan.panels[k].x.scale { #expect(out[i].panel.x.scale == out[k].panel.x.scale, "\(profile.id), x") }
                if plan.panels[i].y.scale == plan.panels[k].y.scale { #expect(out[i].panel.y.scale == out[k].panel.y.scale, "\(profile.id), y") }
                if plan.panels[i].y.scale == plan.panels[k].y.scale { #expect(out[i].panel.y.hidden == out[k].panel.y.hidden, "\(profile.id), axis") }
            } }
        }
    }
    let facets = try plan("keyed-measures/bar/faceted-category-column")
    #expect(facets.finished(0, .refined, width: 180, height: 260, measure: wide).values.count == 3)
}

@Test func groupsAndBothSidesGetTheirValues() throws {
    let groups = finished(try plan("keyed-measures/bar/grouped-column"))
    #expect(groups.values.count == 8 && groups.panel.y.hidden)
    #expect(groups.values[0].shift < 0 && abs(groups.values.reduce(0) { $0 + $1.shift }) < 1e-9)
    // A pyramid writes both sides without a sign, as its axis does.
    let pyramid = finished(try plan("keyed-measures/bar/population-pyramid"))
    #expect(pyramid.values.count == 18 && pyramid.values.allSatisfy { !$0.text.hasPrefix("−") } && pyramid.panel.x.hidden)
    #expect(Set(pyramid.values.map(\.side)) == [.leading, .trailing])
    let sides = finished(try plan("keyed-measures/bar/diverging-stacked-bar"))
    #expect(sides.values.contains { $0.text == "−14" })
}

@Test func sharesStandInTheirPieces() throws {
    let plan = try plan("keyed-measures/bar/horizontal-stacked-proportion"), out = finished(plan)
    #expect(out.values.count == 9 && out.values.allSatisfy { $0.side == .center && $0.text.hasSuffix(" %") } && out.panel.x.hidden)
    // One piece without room, and the axis stays for all.
    let narrow = finished(plan, width: 250)
    #expect(narrow.values.isEmpty && !narrow.panel.x.hidden)
}

@Test func dotsGetValuesAndAGuide() throws {
    let dots = finished(try plan("keyed-measures/dot/category-dot"))
    #expect(dots.values.count == 10 && dots.panel.x.hidden && dots.markRadius == 5)
    guard case .rules(let guides)? = dots.panel.layers.first else { Issue.record("no guides"); return }
    #expect(guides.count == 10)
    let ranges = finished(try plan("keyed-measures/dot/category-range-comparison"))
    #expect(ranges.values.filter { $0.side == .leading }.map(\.text) == ["12", "18", "8", "5"])
}

@Test func barsInFrontAreSolid() throws {
    let plan = try plan("keyed-measures/bar/overlapping-category-bars")
    #expect(plan.finishedLegend(.refined).map(\.paint.opacity) == [0.4, 1] && plan.finishedLegend(.plain) == plan.legend)
}

@Test func numbersOnMarksAreGrouped() throws {
    let request = ChartRequest(selector: "indexed-series/funnel/ordered-stage-funnel", data: [["stage": "Seen", "value": 250000], ["stage": "Paid", "value": 640]],
                               context: ["order": ["Seen", "Paid"], "unit": "people"], parameters: [:])
    let texts = finished(try ChartPlan(request)).panel.layers.flatMap { if case .labels(let labels) = $0 { labels.map(\.text) } else { [String]() } }
    #expect(texts.contains("250,000") && texts.contains("640"))
}

@Test func numbersStandAboveThinColumns() throws {
    let request = ChartRequest(selector: "indexed-series/waterfall/waterfall-contributions",
                               data: [["step": "Start", "value": 100, "kind": "total"], ["step": "Fee", "value": -1, "kind": "change"], ["step": "End", "kind": "total"]],
                               context: ["unit": "EUR"], parameters: ["showZeroRule": true])
    let labels = finished(try ChartPlan(request)).panel.layers.flatMap { if case .labels(let labels) = $0 { labels } else { [Layer.Label]() } }
    #expect(labels.map(\.anchor) == [.center, .above, .center] && labels[1].y == .number(100) && labels[1].paint.role == .label)
}
