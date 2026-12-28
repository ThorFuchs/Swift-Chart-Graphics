// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
@testable import ChartGraphicsStyles
import Foundation
import Testing

private let column = "keyed-measures/bar/vertical-category-column", ranked = "keyed-measures/bar/horizontal-ranked-bar", stacked = "keyed-measures/bar/stacked-absolute-column"
private let ring = "keyed-measures/composition/radial-part-to-whole", pareto = "keyed-measures/bar/pareto-column"

private func others(_ role: String = "category", _ label: String = "Other", note: JSONValue? = nil, _ entries: [(String, Double)] = [("Greece", 9), ("Malta", 4), ("Cyprus", 7)]) -> JSONValue {
    var out: [String: JSONValue] = ["role": .string(role), "label": .string(label), "entries": .array(entries.map { ["name": .string($0.0), "value": .number($0.1)] })]
    if let note { out["note"] = note }
    return .object(out)
}
private func chart(_ selector: String, _ values: KeyValuePairs<String, Double>, order: String? = nil, others: JSONValue? = others()) -> ChartRequest {
    var context: [String: JSONValue] = ["unit": "visits"]
    if [column, ranked].contains(selector) { context["categoryOrder"] = .array(values.map { .string($0.key) }) }
    return ChartRequest(selector: selector, data: .array(values.map { ["category": .string($0), "value": .number($1)] }), context: .object(context),
                        parameters: order.map { ["order": .string($0)] } ?? [:], others: others)
}
private func issue(_ request: ChartRequest) -> String {
    do { _ = try ChartPlan(request); return "accepted" } catch let issue as ChartIssue { return "\(issue.code.rawValue) \(issue.path)" } catch { return "\(error)" }
}
private func bars(_ plan: ChartPlan) -> [Layer.Bar] { plan.panels.flatMap(\.layers).flatMap { if case .bars(let bars, _) = $0 { bars } else { [Layer.Bar]() } } }

// MARK: Place and colour

/// Every profile whose members can be gathered, with the last member of its example as the gathered one.
@Test(arguments: [
    (ring, "category"), ("keyed-measures/unit/waffle-composition", "component"), ("keyed-measures/seat-layout/semicircular-seat-map", "group"),
    (column, "category"), (ranked, "category"), (pareto, "category"), ("keyed-measures/dot/lollipop-comparison", "category"), ("keyed-measures/dot/category-dot", "category"),
    ("keyed-measures/unit/isotype-unit", "category"), (stacked, "segment"), ("keyed-measures/bar/stacked-proportion-column", "segment"), ("keyed-measures/bar/grouped-column", "segment"),
    ("keyed-measures/bar/horizontal-stacked-composition", "component"), ("keyed-measures/bar/horizontal-stacked-proportion", "component"), ("keyed-measures/marimekko/marimekko", "component"),
    ("keyed-measures/composition/concentric-ring-composition", "category"), ("keyed-measures/bar/faceted-category-column", "category"), ("indexed-series/area/stacked-absolute-area", "series"),
    ("indexed-series/area/stacked-proportion-area", "series"), ("indexed-series/area/streamgraph", "series"), ("sample-populations/histogram/stacked-frequency-histogram", "component"),
])
func theGatheredMemberIsGrey(selector: String, role: String) throws {
    let example = try ChartContract.contract(for: selector).example
    let names = example.data.arrayValue?.compactMap { $0[role]?.stringValue } ?? []
    let last = try #require(example.context["\(role)Order"]?.arrayValue?.last?.stringValue ?? names.last)
    // What comes first in the data comes first in the drawing, so the rows of the last member have to come last.
    let rows = (example.data.arrayValue ?? []).filter { $0[role]?.stringValue != last } + (example.data.arrayValue ?? []).filter { $0[role]?.stringValue == last }
    var request = ChartRequest(selector: selector, data: .array(rows), context: example.context, parameters: example.parameters)
    if selector == pareto { request.context = ["unit": "complaints", "restCategory": .string(last)] }
    // The statement moves a member that would be higher in the ranking, so here it has the least.
    if selector == ranked { request.data = .array(rows.dropLast() + [["category": .string(last), "value": 1]]) }
    let before = try ChartPlan(request)
    request.others = others(role, last, note: true)
    let plan = try ChartPlan(request)

    #expect(!before.colorRoles.contains(.gathered) && plan.colorRoles.contains(.gathered))
    // Nothing moves, and no other member changes its colour.
    #expect(plan.items == before.items && plan.table == before.table)
    #expect(plan.panels.map(\.x) == before.panels.map(\.x) && plan.panels.map(\.y) == before.panels.map(\.y))
    let grey = plan.legend.filter { $0.paint.role == .gathered }
    #expect(plan.legend.map(\.label) == before.legend.map(\.label) && grey.allSatisfy { $0.label == last })
    #expect(zip(plan.legend, before.legend).allSatisfy { $0 == $1 || $0.paint.role == .gathered })
    #expect(before.categoricalCount == 0 || selector == pareto || plan.categoricalCount == before.categoricalCount - 1)
    let theme = try ChartTheme(profile: .rounded, context: .standard)
    #expect(try theme.palette(for: plan)[.gathered] != nil)
}

@Test func theGatheredBarComesLastInEveryOrder() throws {
    let values: KeyValuePairs = ["A": 5.0, "B": 9, "C": 7, "Other": 20]
    func names(_ selector: String, _ order: String?) throws -> [String] {
        let plan = try ChartPlan(chart(selector, values, order: order)), found = bars(plan)
        #expect(found.filter { $0.paint.role == .gathered }.map(\.category) == ["Other"] && found.filter { $0.paint.role == .area }.count == (selector == pareto ? 0 : 3))
        return found.map(\.category)
    }
    #expect(try names(column, "descending") == ["B", "C", "A", "Other"])
    #expect(try names(column, "ascending") == ["A", "C", "B", "Other"])
    #expect(try names(ranked, "descending") == ["B", "C", "A", "Other"])
    #expect(try names(ranked, nil).last == "Other" && names(pareto, nil) == ["B", "C", "A", "Other"])
    // Without the statement a member with this name is one like the others.
    #expect(try bars(ChartPlan(chart(column, values, order: "descending", others: nil))).map(\.category) == ["Other", "B", "C", "A"])
}

@Test func aGatheredColumnOfAStackKeepsTheColoursOfItsSegments() throws {
    let data: [JSONValue] = ["2024", "2025", "Other"].flatMap { year in ["Shop", "Online"].map { ["category": .string(year), "segment": .string($0), "value": 3] } }
    let plan = try ChartPlan(ChartRequest(selector: stacked, data: .array(data), context: ["unit": "visits", "categoryOrder": ["2024", "2025", "Other"], "segmentOrder": ["Shop", "Online"]], others: others()))
    #expect(!plan.colorRoles.contains(.gathered) && plan.categoricalCount == 2)
}

@Test func theGreyIsAPaleMarkInEveryTheme() throws {
    let themes = try [ChartTheme(profile: .rounded, context: .standard), ChartTheme(profile: .rounded, context: .midnight), ChartTheme(profile: .v1, context: .standard), ChartTheme(profile: .v1, context: .editorial)]
    for theme in themes {
        let grey = try theme.color(.gathered)
        #expect(ChartTheme.contrast(grey, theme.background) >= 3 && ChartTheme.contrast(grey, theme.background) <= 4)
        #expect(try ChartTheme.contrast(theme.color(.contrast(on: .gathered)), grey) >= 3)
        #expect(!theme.colors.contains(grey))
    }
}

@Test func aNinthPartFitsThePaletteWhenItIsGathered() throws {
    var values = (1...8).map { ["category": .string("Part \($0)"), "value": .number(Double(20 - $0))] as JSONValue }
    values.append(["category": "Other", "value": 30])
    let theme = try ChartTheme(profile: .rounded, context: .standard)
    var request = ChartRequest(selector: ring, data: .array(values), context: ["unit": "visits"])
    #expect(throws: ChartThemeError.paletteOverflow(requested: 9, available: 8)) { try theme.palette(for: ChartPlan(request)) }
    request.others = others()
    #expect(try theme.palette(for: ChartPlan(request)).count > 8)
}

// MARK: The note

@Test func theNoteNamesTheEntriesFromTheLargestOn() throws {
    #expect(try ChartPlan(chart(column, ["A": 5, "Other": 20])).othersNote == nil)
    let plan = try ChartPlan(chart(column, ["A": 5, "Other": 20], others: others(note: true)))
    let note = try #require(plan.othersNote)
    #expect(note.text(width: 1000) { Double($0.count) } == "Other: Greece\u{A0}9, Cyprus\u{A0}7, Malta\u{A0}4")
    #expect(plan.summary.hasSuffix("Other: Greece 9, Cyprus 7, Malta 4.") && plan.colorRoles.contains(.muted))
}

@Test func aLongNoteEndsWithTheSumOfTheRest() throws {
    let entries = (1...40).map { ("Country \($0)", Double(41 - $0) / 10) }
    let german = try #require(try ChartPlan(chart(column, ["A": 90, "Sonstige": 82], others: others("category", "Sonstige", note: ["more": "und {count} weitere"], entries)), format: .german).othersNote)
    let text = german.text(width: 60) { Double($0.count) }, lines = text.split(separator: "\n")
    #expect(lines.count == 3 && lines.allSatisfy { $0.count <= 60 } && text.hasPrefix("Sonstige: Country\u{A0}1\u{A0}4, Country\u{A0}2\u{A0}3,9,"))
    // What is named and the rest are the whole: 4 + 3.9 + … + 0.1 = 82.
    let shown = text.split(separator: "Country").count - 1, rest = (shown + 1...40).reduce(0) { $0 + 41 - $1 }
    #expect(shown > 3 && text.hasSuffix("und\u{A0}\(40 - shown)\u{A0}weitere\u{A0}(\(ChartNumberFormat.german.string(Double(rest) / 10)))"))
    // One more would not fit.
    #expect(!TextLines.broken(german.text(first: shown + 1), width: 60, most: 3, splitsWords: false) { Double($0.count) }.whole)
    // A narrow drawing has no more than three lines either.
    #expect(german.text(width: 8) { Double($0.count) }.split(separator: "\n").count <= 3)
}

// MARK: What is refused

@Test func aStatementThatDoesNotFitTheDataIsRefused() throws {
    let values: KeyValuePairs = ["A": 5.0, "Other": 20]
    #expect(issue(chart(column, values)) == "accepted")
    #expect(issue(chart(column, ["Other": 20, "A": 5])) == "order /others/label")
    #expect(issue(chart(column, values, others: others("category", "Rest"))) == "membership /others/label")
    #expect(issue(chart(column, values, others: others("segment"))) == "unsupported /others/role")
    #expect(issue(chart(column, values, others: ["role": "category"])) == "schema /others")
    #expect(issue(chart(column, values, others: ["role": "category", "label": "Other", "max": 3])) == "schema /others/max")
    #expect(issue(chart(column, values, others: others(note: ["more": "and more"]))) == "schema /others/note")
    #expect(issue(chart(column, values, others: ["role": "category", "label": "Other", "entries": [["name": "B"]]])) == "schema /others/entries/0")
    let lines = "indexed-series/line/numeric-multiseries-line", example = try ChartContract.contract(for: lines).example
    #expect(issue(ChartRequest(selector: lines, data: example.data, context: example.context, parameters: example.parameters, others: others("series"))) == "unsupported /others")
}

@Test func aRequestAsTextTakesOthers() throws {
    let text = #"{"selector": "keyed-measures/composition/radial-part-to-whole", "data": [{"category": "A", "value": 5}, {"category": "Other", "value": 3}], "context": {"unit": "visits"}, "others": {"role": "category", "label": "Other"}}"#
    #expect(try ChartPlan(ChartRequest(json: Data(text.utf8))).legend.map(\.paint.role) == [.categorical(0), .gathered])
}
