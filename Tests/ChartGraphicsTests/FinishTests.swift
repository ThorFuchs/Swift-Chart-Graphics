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
    #expect(TextLines.broken("Dampfschifffahrt", width: 8, most: 4, measure: width) == ("Dampf-\nschiff-\nfahrt", true))
    // A hyphen of the word is not written twice, and no single letter stands alone before it.
    #expect(TextLines.broken("Nordrhein-Westfalen", width: 10, most: 4, measure: width) == ("Nordrhein-\nWestfalen", true))
    #expect(TextLines.broken("Mecklenburg-Vorpommern", width: 11, most: 4, measure: width) == ("Mecklen-\nburg-\nVorpommern", true))
    // A syllable begins at a single consonant before a vowel, and letters of one sound stay together.
    #expect(TextLines.broken("Donaudampfschifffahrtsgesellschaft", width: 24, most: 4, measure: width) == ("Donaudampfschifffahrts-\ngesellschaft", true))
    #expect(TextLines.broken("Donaudampfschifffahrtsgesellschaft", width: 25, most: 4, measure: width) == ("Donaudampfschifffahrts-\ngesellschaft", true))
    #expect(TextLines.broken("Grundstücksverkehrsgenehmigung", width: 14, most: 4, measure: width) == ("Grundstücks-\nverkehrsgeneh-\nmigung", true))
    #expect(TextLines.broken("Dampfschifffahrt", width: 7, most: 3, measure: width) == ("Dampf-\nschiff-\nfahrt", true))
    // Full lines hold more, so syllables give way before a name is cut. Digits have none.
    #expect(TextLines.broken("Dampfschifffahrt", width: 9, most: 2, measure: width) == ("Dampfsch-\nifffahrt", true))
    #expect(TextLines.broken("123456789", width: 5, most: 4, measure: width) == ("1234-\n56789", true))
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
    let first = try ChartTheme(profile: .rounded, context: .standard, scales: .v1).categorical(count: 3)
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

private func layers<T>(_ panel: Panel, _ pick: (Layer) -> [T]?) -> [T] { panel.layers.flatMap { pick($0) ?? [] } }
private func dots(_ panel: Panel) -> [Layer.Point] { layers(panel) { if case .points(let p) = $0 { p } else { nil } } }

@Test func referencesStepBack() throws {
    let plan = try plan("indexed-series/line/series-with-reference"), out = finished(plan)
    #expect(out.names.map(\.role) == [.categorical(0), .muted])
    let lines = layers(out.panel) { if case .lines(let l) = $0 { l } else { nil } }
    #expect(lines.first { $0.id == "reference" }.map { $0.paint.role == .muted && !$0.stroke.dash.isEmpty } == true)
    // Lines and the areas between them keep one legend.
    let difference = try ChartGraphicsTests.plan("indexed-series/difference/difference-area")
    #expect(difference.namesAtEnds(.refined, width: 600, measure: wide).isEmpty)
    #expect(difference.finishedLegend(.refined).last?.paint.role == .muted && difference.finishedLegend(.plain) == difference.legend)
}

@Test func ranksHaveTheirNamesBesideThePlot() throws {
    let plan = try plan("indexed-series/rank-change/rank-bump-series"), out = finished(plan)
    #expect(Set(out.names.map(\.text)) == ["Harbour crew", "Swim team", "Rowing club"] && Set(out.names.map(\.role)).count == 3)
    #expect(layers(out.panel) { if case .labels(let l) = $0 { l } else { nil } }.isEmpty)
    #expect(dots(out.panel).count == 15 && out.gridEnd == 4)
    guard case .number(_, let high) = out.panel.x.scale else { Issue.record("no numbers"); return }
    // The longest name fits between the last stage and the edge.
    #expect((high - 4) / high * 600 >= 12 * 6.5)
}

@Test func slopesCarryTheirValues() throws {
    let selector = "indexed-series/rank-change/slope-comparison", out = finished(try plan(selector))
    #expect(out.values.contains { $0.text == "Reading  61" && $0.side == .leading } && out.values.contains { $0.text == "74  Reading" && $0.side == .trailing })
    #expect(out.panel.y.hidden && out.caption == "test score in points" && dots(out.panel).count == 6)
    let close: JSONValue = [["entity": "A", "stage": "a", "value": 10], ["entity": "A", "stage": "b", "value": 90], ["entity": "B", "stage": "a", "value": 10.5], ["entity": "B", "stage": "b", "value": 20]]
    let near = finished(try ChartPlan(ChartRequest(selector: selector, data: close, context: ["stageOrder": ["a", "b"], "unit": "points"])))
    let left = near.values.filter { $0.side == .leading }.compactMap { if case .number(let y) = $0.y { y } else { nil } }.sorted()
    guard left.count == 2, case .number(let low, let high) = near.panel.y.scale else { Issue.record("no names"); return }
    #expect((left[1] - left[0]) / (high - low) * 305 >= 14.9)
    // Without room for the names the axis stays.
    let narrow = finished(try plan(selector), width: 200)
    #expect(narrow.values.isEmpty && !narrow.panel.y.hidden)
}

@Test func everySeasonEndsWithADot() throws {
    #expect(dots(finished(try plan("indexed-series/line/seasonal-cycle-plot")).panel).count == 4)
}

@Test func aRangeShowsItsBounds() throws {
    let plan = try plan("indexed-series/difference/interval-range-series"), out = finished(plan)
    let edges = layers(out.panel) { if case .shapes(let s) = $0 { s } else { nil } }
    #expect(edges.count == 2 && edges.allSatisfy { $0.steps.count == 12 })
    #expect(out.panel.x.scale == .number(lower: 1, upper: 12))
}

@Test func curvesHaveTheirNamesAtTheirPeaks() throws {
    let selector = "sample-populations/density/overlapping-density-curves", plan = try plan(selector), out = finished(plan)
    #expect(plan.namesAtEnds(.refined, width: 600, measure: wide) == ["Morning", "Evening"] && out.names.isEmpty)
    #expect(out.values.map(\.text) == ["Morning", "Evening"] && out.values.allSatisfy { $0.side == .above })
    // The highest name has a line of text free above it.
    guard case .number(let low, let high) = out.panel.y.scale, case .number(let top)? = out.values.first?.y else { Issue.record("no numbers"); return }
    #expect((high - top) / (high - low) * 305 >= 14)
    // Close peaks keep the legend, without dashes unless colour is not enough.
    let near: [JSONValue] = [("A long name", 4.0), ("Another long name", 4.5)].flatMap { name, peak in (0...9).map { ["series": .string(name), "x": .number(Double($0)), "density": .number(max(0, 0.2 - 0.04 * abs(Double($0) - peak)))] } }
    let close = try ChartPlan(ChartRequest(selector: selector, data: .array(near), context: ["densityUnit": "d", "method": "m", "xUnit": "u"], parameters: ["showLegend": true]))
    #expect(close.namesAtEnds(.refined, width: 600, measure: wide).isEmpty && finished(close).values.isEmpty)
    func dashes(_ entries: [LegendEntry]) -> [Bool] { entries.map { if case .line(let stroke) = $0.swatch { !stroke.dash.isEmpty } else { false } } }
    #expect(dashes(close.finishedLegend(.refined)) == [false, false] && dashes(close.finishedLegend(.refined, keepsDashes: true)) == [false, true])
}

@Test func modelsStepBackBehindObservations() throws {
    let out = finished(try plan("sample-populations/model-diagnostic/empirical-theoretical-density"))
    let lines = layers(out.panel) { if case .lines(let l) = $0 { l } else { nil } }
    #expect(lines.map(\.paint.role) == [.categorical(0), .muted] && dots(out.panel).isEmpty && out.names.isEmpty)
    let estimates = finished(try plan("sample-populations/estimate-interval/forest-effect-interval"))
    let rules = layers(estimates.panel) { if case .rules(let r) = $0 { r } else { nil } }
    #expect(rules.first?.paint.role == .muted && rules.dropFirst().allSatisfy { $0.paint == Paint(.area, opacity: 0.35) && $0.stroke.width == 5 })
}

@Test func stackedDotsTouch() throws {
    let out = finished(try plan("sample-populations/dot/stacked-observation-dots"))
    guard case .number(let low, let high) = out.panel.y.scale, let radius = dots(out.panel).first?.radius else { Issue.record("no dots"); return }
    let step = (350 - 3 * 15) / (high - low)
    #expect(radius > 5 && 2 * radius <= step && 2 * radius >= step * 0.85)
}

@Test func declaredDotSizesStay() throws {
    let selector = "multivariate-observations/scatter/xy-scatter", example = try ChartContract.contract(for: selector).example
    var parameters = example.parameters.objectValue ?? [:]
    #expect(dots(finished(try plan(selector)).panel).allSatisfy { $0.radius == 4.5 && $0.outlined })
    parameters["pointRadius"] = 8
    let large = try ChartPlan(ChartRequest(selector: selector, data: example.data, context: example.context, parameters: .object(parameters)))
    #expect(dots(finished(large).panel).allSatisfy { $0.radius == 6 })
}

@Test func connectionsStepBackBehindNodes() throws {
    let network = finished(try plan("graphs/network/positioned-network"))
    #expect(layers(network.panel) { if case .shapes(let s) = $0 { s } else { nil } }.allSatisfy { $0.line == Paint(.muted, opacity: 0.5) })
    let circles = finished(try plan("trees/hierarchy-layout/weighted-packed-containment"))
    #expect(layers(circles.panel) { if case .shapes(let s) = $0 { s } else { nil } }.allSatisfy { $0.line == nil && $0.fill != nil })
}

@Test func aislesHaveNoNumber() throws {
    let plan = try plan("indexed-grids/seat-grid/seat-grid")
    #expect(plan.panels[0].x.ticks.contains { $0.value == 4 })
    #expect(finished(plan).panel.x.ticks.map(\.value) == [1, 2, 3, 5, 6, 7, 8, 10, 11, 12])
}

@Test func routesAreSolidUnlessColourIsNotEnough() throws {
    let plan = try plan("fields/planar-path/planar-route-paths")
    func dashed(_ keeps: Bool) -> Bool {
        let out = plan.finished(0, .refined, width: 600, height: 350, keepsDashes: keeps, measure: wide)
        return layers(out.panel) { if case .shapes(let s) = $0 { s } else { nil } }.contains { !$0.stroke.dash.isEmpty }
    }
    #expect(!dashed(false) && dashed(true))
}

@Test func namesUnderArcsStandInRows() throws {
    let nodes = (0..<18).map { "Chapter \($0)" }
    let links: [JSONValue] = (1..<18).map { ["source": .string(nodes[$0 - 1]), "target": .string(nodes[$0])] }
    let selector = "graphs/network/arc-network"
    let names = layers(finished(try ChartPlan(ChartRequest(selector: selector, data: .array(links), context: ["nodeOrder": .array(nodes.map { .string($0) })], parameters: ["strokeOpacity": 0.8]))).panel) { if case .labels(let l) = $0 { l } else { nil } }
    #expect(names.count == 18 && Set(names.map(\.distance)).count > 1 && names.allSatisfy { !$0.movable })
    let few = layers(finished(try plan(selector)).panel) { if case .labels(let l) = $0 { l } else { nil } }
    #expect(Set(few.map(\.distance)).count == 1)
}

@Test func lowPanelsHaveFewerNumbers() throws {
    let plan = try plan("multivariate-observations/scatter/xy-scatter")
    func ticks(_ height: Double) -> Int { plan.finished(0, .refined, width: 200, height: height, measure: wide).panel.y.ticks.count }
    #expect(ticks(90) < ticks(350) && ticks(90) >= 2)
}

private func texts(_ panel: Panel) -> [Layer.Label] { layers(panel) { if case .labels(let l) = $0 { l } else { nil } } }

@Test func aGaugeShowsOneLargeNumber() throws {
    let plan = try plan("keyed-measures/gauge/bounded-value-gauge")
    #expect(texts(finished(plan, .plain).panel).allSatisfy { $0.scale == nil })
    for (width, height) in [(600.0, 350.0), (300, 200), (160, 120)] {
        let panel = finished(plan, width: width, height: height).panel, labels = texts(panel)
        let number = try #require(labels.first { $0.role == .chartTitle })
        #expect((number.scale ?? 0) >= (width > 500 ? 2.5 : 1) && labels.contains { $0.text == "bar" && $0.paint.role == .muted })
        // With equal units on both axes, as it is drawn.
        guard case .number(let a, let b) = panel.x.scale, case .number(let c, let d) = panel.y.scale else { Issue.record("no scale"); return }
        let unit = min(width / (b - a), height / (d - c)), frame = PlanRect(x: 0, y: 0, width: unit * (b - a), height: unit * (d - c))
        let left = LabelLayout.place(labels, in: PlotTransform(panel: panel, frame: frame), bounds: frame.grown(20)) { label in
            let lines = label.text.split(separator: "\n").map { wide(String($0), label.role) }, scale = label.scale ?? 1
            return ((lines.map(\.width).max() ?? 0) * scale, lines.reduce(0) { $0 + $1.height } * scale)
        }.omitted
        #expect(width < 200 || left.isEmpty, "\(width): \(left.map(\.text))")
    }
}

@Test func symbolsStandTogetherWithTheirAmount() throws {
    let plan = try plan("keyed-measures/unit/isotype-unit"), out = finished(plan)
    #expect(out.panel.x.hidden && out.values.count == plan.table.rows.count && Set(dots(out.panel).map(\.radius)).count == 1)
    for value in out.values {
        #expect(value.x == .number(Double(dots(out.panel).filter { $0.y == value.y }.count)))
    }
    // Symbols never touch, and the places of the plain plan stay.
    let unit = PlotTransform(panel: out.panel, frame: PlanRect(x: 0, y: 0, width: 500, height: 300)).unit
    #expect(dots(out.panel)[0].radius * 2 < unit.x && dots(out.panel).map(\.x) == dots(plan.panels[0]).map(\.x))
}

@Test func partsOfAWholeCarryTheirNumbers() throws {
    let waffle = try plan("keyed-measures/unit/waffle-composition").legendShares
    #expect(waffle.count > 1 && abs(waffle.reduce(0, +) - 1) < 1e-9)
    #expect(try plan("keyed-measures/bar/grouped-column").legendShares.isEmpty)
    let seats = try plan("keyed-measures/seat-layout/semicircular-seat-map")
    #expect(seats.finishedLegend(.plain) == seats.legend && seats.finishedLegend(.refined).allSatisfy { $0.label.last?.isNumber == true })
    let fields = try finished(plan("keyed-measures/marimekko/marimekko"))
    #expect(fields.panel.y.hidden && !fields.values.isEmpty && fields.values.allSatisfy { $0.text.hasSuffix(" %") })
}

private func marimekko(_ groups: [(String, Double)]) throws -> ChartPlan {
    let rows = groups.flatMap { name, total in [("Wind", 0.75), ("Sun", 0.25)].map { part, share in
        JSONValue.object(["group": .string(name), "component": .string(part), "value": .number(total * share)])
    } }
    return try ChartPlan(ChartRequest(selector: "keyed-measures/marimekko/marimekko", data: .array(rows), context: .object(["unit": .string("TWh")])))
}

/// Names of columns never turn: a share moves below its name, and a narrow column gets a number with a footnote.
@Test func columnNamesStayUpright() throws {
    let few = finished(try marimekko([("Europe", 50), ("Asia", 50)]))
    #expect(few.lines.isEmpty && few.footnote == nil)
    let plan = try marimekko([("Europe", 215), ("Asia", 426), ("North America", 228), ("South America", 73), ("Africa", 46), ("Oceania", 12)])
    let six = finished(plan)
    #expect(six.panel.x.ticks.map { six.lines[$0.label] ?? "" } == ["Europe\n21.5 %", "Asia\n42.6 %", "North America\n22.8 %", "1)", "2)", "3)"])
    #expect(six.footnote?.replacing("\u{a0}", with: " ").contains("1) South America 7.3 %") == true && six.footnote?.contains("Oceania") == true)
    // Ten columns of one point each cannot have a number each.
    let many = finished(try marimekko([("Rest", 990)] + (1...10).map { ("Island \($0)", 1) }))
    #expect(many.panel.x.ticks.count == 2 && many.lines.values.contains("1\u{2013}10)") && many.footnote?.contains("10)\u{a0}Island\u{a0}10") == true)
    // Texts next to each other keep their distance.
    for width in stride(from: 240.0, through: 900, by: 60) {
        let panel = finished(plan, width: width), room = width - 40
        guard !panel.lines.isEmpty else { continue }
        let spans = panel.panel.x.ticks.map { tick in
            let half = (panel.lines[tick.label] ?? tick.label).split(separator: "\n").map { Double($0.count) * 6.5 }.max()! / 2
            return (tick.value * room - half, tick.value * room + half)
        }
        #expect(zip(spans, spans.dropFirst()).allSatisfy { $0.1 < $1.0 }, "\(width)")
    }
    #expect(finished(plan, width: 200, height: 60).lines.isEmpty && finished(plan, .plain).lines.isEmpty)
}

@Test func whatNotesSaidStaysReadable() throws {
    let rings = try plan("keyed-measures/composition/concentric-ring-composition"), order = try #require(rings.table.columns.firstIndex(of: "ring"))
    let large = finished(rings, width: 600, height: 340)
    #expect(large.caption == nil && Set(texts(large.panel).map(\.text)) == Set(rings.table.rows.map { $0[order] }))
    #expect(finished(rings, width: 110, height: 90).caption == rings.subject && finished(rings, .plain).caption == nil)
    let frames = try finished(plan("indexed-series/rank-frames/ranked-bar-sequence"))
    #expect(frames.caption?.contains("Frame ") == true)
    #expect(try finished(plan("indexed-series/bar/radial-seasonal-bars")).caption != nil)
}

@Test func aNumberWiderThanItsStageStandsBesideIt() throws {
    let plan = try plan("indexed-series/funnel/stage-funnel-comparison")
    let wide = texts(finished(plan, width: 900).panel), narrow = texts(finished(plan, width: 130).panel)
    #expect(narrow.filter { $0.anchor == .center }.count < wide.filter { $0.anchor == .center }.count)
    for label in narrow where label.anchor == .trailing { #expect(label.paint.role == .label) }
}
