// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
import DiagramProfiles
import Foundation
import Testing

private let gauge = "keyed-measures/gauge/bounded-value-gauge"
private let rings = "keyed-measures/gauge/concentric-progress-rings"
private let pictures = "multivariate-observations/scatter/image-scatter"
private let hierarchy = "trees/hierarchy-layout/radial-hierarchy"
private let states = "indexed-series/state-timing/state-timing-traces"
private let events = "indexed-series/timeline/ordered-event-timeline"

private func catalogueExample(_ selector: String) throws -> ChartRequest {
    let example = try ChartContract.contract(for: selector).example
    return ChartRequest(selector: selector, data: example.data, context: example.context, parameters: example.parameters)
}

private func issue(_ selector: String, _ data: JSONValue, _ context: JSONValue = [:]) -> ChartIssue? {
    do { _ = try ChartPlan(ChartRequest(selector: selector, data: data, context: context)); return nil } catch { return error as? ChartIssue }
}

/// The catalogue may change an example or tighten a schema in any release. Its own examples have to draw.
@Test func catalogueExamplesDraw() throws {
    for (selector, contract) in try ChartContract.all().sorted(by: { $0.key < $1.key }) {
        do {
            let request = try catalogueExample(selector), plan = try ChartPlan(request)
            #expect(PlanAudit.problems(plan).isEmpty, "\(selector)")
            #expect(plan.table.columns == contract.schemas.fields, "\(selector)")
            #expect(plan.table.rows.count == request.data.arrayValue?.count, "\(selector)")
            #expect(plan.summary.hasPrefix(contract.purpose), "\(selector)")
        } catch { Issue.record("\(selector): \(error)") }
    }
}

@Test func everyKeywordOfTheContractsIsChecked() throws {
    for (selector, contract) in try ChartContract.all() {
        for schema in [contract.dataSchema, contract.contextSchema, contract.parameterSchema] {
            #expect(SchemaValidator.unsupported(in: schema).isEmpty, "\(selector)")
        }
    }
}

@Test func earlierInputsDiffer() throws {
    let earlier = try InputSchemas.earlier.get(), contracts = try ChartContract.all()
    #expect(earlier.count == 74)
    for (selector, schemas) in earlier {
        let current = try #require(contracts[selector]).schemas
        #expect((schemas.dataSchema, schemas.contextSchema, schemas.parameterSchema) != (current.dataSchema, current.contextSchema, current.parameterSchema), "\(selector)")
    }
}

/// One chart in both formats gives the same marks.
@Test func bothFormatsDrawTheSame() throws {
    func same(_ selector: String, _ data: JSONValue, _ context: JSONValue, as earlier: JSONValue, _ earlierContext: JSONValue, titles: Bool = true) throws {
        let request = ChartRequest(selector: selector, data: data, context: context), new = try ChartPlan(request)
        #expect(try Input(request, format: .posix).isCurrent, "\(selector)")
        let old = try ChartPlan(ChartRequest(selector: selector, data: earlier, context: earlierContext))
        #expect(titles ? new.panels == old.panels : new.panels.map(\.layers) == old.panels.map(\.layers), "\(selector)")
        #expect(new.legend == old.legend, "\(selector)")
    }
    try same(gauge, [["label": "Tank", "value": 310]], ["minimum": 50, "maximum": 450, "unit": "l"],
             as: [["name": "Tank", "value": 310, "lower": 50, "upper": 450]], ["unit": "l", "overflowPolicy": "reject"])
    try same(rings, [["category": "Steps", "value": 7, "maximum": 10]], [:],
             as: [["name": "Steps", "value": 7, "lower": 0, "upper": 10, "unit": "k"]], ["overflowPolicy": "reject"])
    try same(states, [["signal": "A", "time": 0, "state": "on"], ["signal": "A", "time": 2, "state": "off"]], ["unit": "s", "end": 3],
             as: [["trace": "A", "start": 0, "end": 2, "state": "on"], ["trace": "A", "start": 2, "end": 3, "state": "off"]], ["unit": "s"])
    try same(hierarchy, [["node": "x", "parent": "a", "value": 3], ["node": "a"], ["node": "b", "value": 1]], ["unit": "visits"],
             as: [["node": "x", "parent": "a", "depth": 2, "weight": 3], ["node": "a", "parent": "visits", "depth": 1, "weight": 3],
                  ["node": "b", "parent": "visits", "depth": 1, "weight": 1], ["node": "visits", "parent": "-", "depth": 0, "weight": 4]],
             ["rootSentinel": "-", "weightUnit": "visits"])
    try same("graphs/network/arc-network", [["source": "A", "target": "C"], ["source": "B", "target": "C"]], ["nodeOrder": ["A", "B", "C"]],
             as: [["source": "A", "target": "C", "a": 0, "b": 2], ["source": "B", "target": "C", "a": 1, "b": 2]], ["layout": "ordinal endpoints"])
    try same("indexed-series/area/rank-ribbon",
             [["series": "A", "x": 0, "value": 1], ["series": "B", "x": 0, "value": 1], ["series": "A", "x": 1, "value": 2], ["series": "B", "x": 1, "value": 5]],
             ["unit": "u", "xUnit": "year"],
             as: [["series": "A", "x": 0, "lower": 1, "upper": 2], ["series": "B", "x": 0, "lower": 0, "upper": 1],
                  ["series": "A", "x": 1, "lower": 0, "upper": 2], ["series": "B", "x": 1, "lower": 2, "upper": 7]], ["unit": "u"], titles: false)
    try same("indexed-series/waterfall/waterfall-contributions",
             [["step": "Opening", "kind": "total", "value": 10], ["step": "Service", "kind": "change", "value": 7],
              ["step": "Returns", "kind": "change", "value": -3], ["step": "Closing", "kind": "total"]], ["unit": "u"],
             as: [["step": "Opening", "kind": "total", "start": 0, "end": 10], ["step": "Service", "kind": "change", "start": 10, "end": 17],
                  ["step": "Returns", "kind": "change", "start": 17, "end": 14], ["step": "Closing", "kind": "total", "start": 0, "end": 14]], ["unit": "u"])
    try same("keyed-measures/marimekko/marimekko",
             [["group": "A", "component": "X", "value": 1], ["group": "A", "component": "Y", "value": 3],
              ["group": "B", "component": "X", "value": 6], ["group": "B", "component": "Y", "value": 6]], ["unit": "u"],
             as: [["group": "A", "component": "X", "x1": 0, "x2": 0.25, "y1": 0, "y2": 0.25], ["group": "A", "component": "Y", "x1": 0, "x2": 0.25, "y1": 0.25, "y2": 1],
                  ["group": "B", "component": "X", "x1": 0.25, "x2": 1, "y1": 0, "y2": 0.5], ["group": "B", "component": "Y", "x1": 0.25, "x2": 1, "y1": 0.5, "y2": 1]], ["unit": "u"])
    try same("keyed-measures/unit/waffle-composition", [["component": "A", "value": 70], ["component": "B", "value": 30]], ["unit": "u"],
             as: .array((0..<100).map { ["component": $0 < 70 ? "A" : "B", "column": .number(Double($0 % 10)), "row": .number(Double($0 / 10))] }),
             ["allocation": "one cell per percent", "rounding": "largest remainder"])
    try same("multivariate-observations/radar/radar-profile",
             [["series": "s", "axis": "b", "value": 0.4], ["series": "s", "axis": "a", "value": 0.8], ["series": "s", "axis": "c", "value": 0.6]],
             ["axisOrder": ["a", "b", "c"], "normalization": "share"],
             as: [["series": "s", "axis": 1, "value": 0.4], ["series": "s", "axis": 0, "value": 0.8], ["series": "s", "axis": 2, "value": 0.6]],
             ["axisOrder": "0: a; 1: b; 2: c", "normalization": "share"])
}

/// A key from before a type was renamed or merged still leads to its chart.
@Test func earlierKeysDraw() throws {
    let forwards = try DiagramCatalogue.bundled().forwards.filter { (try? ChartContract.contract(for: $0.value.to.description)) != nil }
    #expect(!forwards.isEmpty)
    for (old, forward) in forwards {
        let example = try catalogueExample(forward.to.description)
        let plan = try ChartPlan(ChartRequest(selector: old.description, data: example.data, context: example.context, parameters: example.parameters))
        #expect(plan.panels == (try ChartPlan(example)).panels, "\(old.description)")
        guard let change = forward.change else { continue }
        // Data in the format of the old type names what has changed.
        #expect(issue(old.description, [["unknown": 1]])?.message.contains(change) == true, "\(old.description)")
    }
}

private func plan(_ selector: String, _ data: JSONValue, _ context: JSONValue = [:], _ parameters: JSONValue = [:]) throws -> ChartPlan {
    try ChartPlan(ChartRequest(selector: selector, data: data, context: context, parameters: parameters))
}
private func blocks(_ plan: ChartPlan) -> [Layer.Block] {
    plan.panels[0].layers.flatMap { layer -> [Layer.Block] in if case .blocks(let all) = layer { all } else { [] } }
}

private let shares: JSONValue = [["node": "all"], ["node": "a", "parent": "all", "value": 6], ["node": "b", "parent": "all"], ["node": "b1", "parent": "b", "value": 1], ["node": "b2", "parent": "b", "value": 3]]

/// Every rectangle has its share of the whole, and none covers another.
@Test func treemapAreasAreShares() throws {
    func area(_ block: Layer.Block) -> Double { (block.x2 - block.x1) * (block.y2 - block.y1) }
    let sorted = blocks(try plan("trees/hierarchy-layout/treemap", shares, ["unit": "u"])).sorted { area($0) < area($1) }
    for (block, share) in zip(sorted, [0.1, 0.3, 0.4, 0.6, 1]) { #expect(abs(area(block) - share) < 1e-9) }
    let leaves = [sorted[0], sorted[1], sorted[3]]
    for (i, a) in leaves.enumerated() {
        for b in leaves.dropFirst(i + 1) {
            #expect(min(a.x2, b.x2) - max(a.x1, b.x1) < 1e-9 || min(a.y2, b.y2) - max(a.y1, b.y1) < 1e-9)
        }
    }
}

/// Leaves share one edge in the order of the rows, and a group stands in the middle of its parts.
@Test func dendrogramPlacesGroupsInTheMiddle() throws {
    let tree = try plan("trees/tree/cluster-dendrogram", [["node": "r", "label": "Root"], ["node": "a", "parent": "r"], ["node": "b", "parent": "r"], ["node": "a1", "parent": "a"], ["node": "a2", "parent": "a"]])
    let labels = tree.panels[0].layers.flatMap { layer -> [Layer.Label] in if case .labels(let all) = layer { all } else { [] } }
    let places = Dictionary(uniqueKeysWithValues: labels.map { ($0.text, [$0.x, $0.y]) })
    #expect(places == ["Root": [.number(-2), .number(-1.25)], "a": [.number(-1), .number(-0.5)], "a1": [.number(0), .number(0)], "a2": [.number(0), .number(-1)], "b": [.number(0), .number(-2)]])
    #expect(tree.items.map(\.label).contains("Root") && tree.table.rows.count == 5)
}

@Test func packedCirclesStayApart() throws {
    let radii = (0..<60).map { 1 + Double(($0 * 37) % 23) }.sorted(by: >)
    let (circles, radius) = CatalogueLayout.cluster(radii)
    for (i, a) in circles.enumerated() {
        #expect(hypot(a.x, a.y) + a.r <= radius * (1 + 1e-9))
        for b in circles[..<i] { #expect(hypot(a.x - b.x, a.y - b.y) >= (a.r + b.r) * (1 - 1e-6)) }
    }
    // The circles fill more than half of the circle around them.
    #expect(radii.reduce(0) { $0 + $1 * $1 } > radius * radius * 0.5)
}

@Test func seatsMatchTheirGroups() throws {
    for count in [1, 2, 7, 60, 735, 2000] {
        let seats = try plan("keyed-measures/seat-layout/semicircular-seat-map", [["group": "a", "seats": .number(Double(count / 3))], ["group": "b", "seats": .number(Double(count - count / 3))]], ["unit": "seats"])
        let shapes = seats.panels[0].layers.flatMap { layer -> [Layer.Shape] in if case .shapes(let all) = layer { all } else { [] } }
        #expect(shapes.count == count)
        #expect(Set(shapes.map(\.steps)).count == count)
        #expect(seats.table.rows.count == 2)
    }
}

/// Arrows run from left to right, except the one that closes a circle.
@Test func networkColumnsFollowTheArrows() throws {
    let links = [("a", "b"), ("b", "c"), ("a", "c"), ("c", "d"), ("d", "b"), ("x", "d")]
    let network = try plan("graphs/network/directed-network", .array(links.map { ["source": .string($0), "target": .string($1)] }))
    let arrows = network.panels[0].layers.flatMap { layer -> [Layer.Arrow] in if case .arrows(let all) = layer { all } else { [] } }
    #expect(arrows.count == links.count)
    let back = arrows.filter { if case (.number(let from), .number(let to)) = ($0.fromX, $0.toX) { from >= to } else { true } }
    #expect(back.count == 1)
}

@Test func partsGetTheLargestRemainder() {
    #expect(CatalogueInput.largestRemainder([1, 1, 1], of: 100) == [34, 33, 33])
    #expect(CatalogueInput.largestRemainder([0, 5], of: 3) == [0, 3])
    #expect(CatalogueInput.largestRemainder([0.4, 99.6], of: 100) == [0, 100])
}

private func labels(_ plan: ChartPlan) -> [Layer.Label] {
    plan.panels.flatMap(\.layers).flatMap { layer -> [Layer.Label] in if case .labels(let labels) = layer { labels } else { [] } }
}

@Test func periodsAndSectionsAreDrawn() throws {
    let data: JSONValue = [["period": "Dawn", "event": "a", "section": "Early"], ["period": "Noon", "event": "b", "section": "Early"],
                           ["period": "Noon", "event": "c", "section": "Early"], ["period": "Dusk", "event": "d", "section": "Late"]]
    let plan = try ChartPlan(ChartRequest(selector: events, data: data, context: [:]))
    #expect(plan.panels[0].x.ticks == [Tick(1, "Dawn"), Tick(2, "Noon"), Tick(3, "Dusk")])
    #expect(plan.panels[0].x.title.isEmpty)
    #expect(Set(labels(plan).map(\.text)) == ["a", "b", "c", "d", "Early", "Late"])
    let early = try #require(labels(plan).first { $0.text == "Early" })
    #expect(early.x == .number(1.5))
    // The heading stands above every event.
    #expect(labels(plan).filter { $0.text.count == 1 }.allSatisfy { label in
        guard case .number(let event) = label.y, case .number(let heading) = early.y else { return false }
        return event < heading
    })
    let ranges = plan.panels[0].layers.flatMap { layer -> [Layer.Rule] in if case .rules(let rules) = layer { rules } else { [] } }
        .filter { $0.direction == .horizontal && $0.from != nil }
    #expect(ranges.map { [$0.from, $0.to] } == [[0.6, 2.4], [2.6, 3.4]])
    #expect(plan.diagnostics.isEmpty && PlanAudit.problems(plan).isEmpty)

    let long = JSONValue.array((1...70).map { ["period": .string("Day \($0)"), "event": .string("e\($0)")] })
    let many = try ChartPlan(ChartRequest(selector: events, data: long, context: [:]))
    #expect(many.panels[0].x.ticks.count <= 30)
    #expect(many.diagnostics.contains { $0.kind == .invisible && $0.message.contains("of 70 periods") })
}

@Test func zonesOfTheGaugeAreDrawn() throws {
    let data: JSONValue = [["label": "Boiler", "value": 1.8]]
    let plan = try ChartPlan(ChartRequest(selector: gauge, data: data, context: ["minimum": 0, "maximum": 4, "unit": "bar", "zones": [["upTo": 1], ["upTo": 2], ["upTo": 4]]]))
    let shapes = plan.panels[0].layers.flatMap { layer -> [Layer.Shape] in if case .shapes(let shapes) = layer { shapes } else { [] } }
    let marks = shapes.filter { $0.id.hasPrefix("zone") }
    #expect(marks.count == 2)
    // Half of the scale is the top of the arc.
    guard case .move(let start) = marks[1].steps[0], case .line(let end) = marks[1].steps[1] else { Issue.record("a mark is a line"); return }
    #expect(abs(start.x) < 1e-9 && abs(end.x) < 1e-9 && start.y >= 1 && end.y > start.y)
    #expect(labels(plan).map(\.text).contains("2") && labels(plan).filter { $0.text == "4" }.count == 1)
    #expect(plan.items[0].value.contains("in the zone from 1 to 2"))
    #expect(plan.diagnostics.isEmpty && PlanAudit.problems(plan).isEmpty)
    // A single zone is the whole scale and has no limit inside.
    let whole = try ChartPlan(ChartRequest(selector: gauge, data: data, context: ["minimum": 0, "maximum": 4, "unit": "bar", "zones": [["upTo": 4]]]))
    let plain = try ChartPlan(ChartRequest(selector: gauge, data: data, context: ["minimum": 0, "maximum": 4, "unit": "bar"]))
    #expect(whole.panels == plain.panels)
}

@Test func eightRingsAreDrawn() throws {
    func rows(_ count: Int) -> JSONValue { .array((1...count).map { ["category": .string("Goal \($0)"), "value": .number(Double($0)), "maximum": 10] }) }
    let plan = try ChartPlan(ChartRequest(selector: rings, data: rows(8), context: [:]))
    #expect(plan.items.count == 8 && PlanAudit.problems(plan).isEmpty)
    #expect(issue(rings, rows(9)) != nil)
}

@Test func picturesTogetherHaveALimit() throws {
    let image = JSONValue.string("data:image/png;base64," + String(repeating: "A", count: 399_000))
    let context: JSONValue = ["xUnit": "a", "yUnit": "b", "pictures": [["picture": "p", "image": image]]]
    func rows(_ count: Int) -> JSONValue { .array((1...count).map { ["x": .number(Double($0)), "y": 1, "asset": "p"] }) }
    #expect(issue(pictures, rows(7), context) == nil)
    let found = issue(pictures, rows(8), context)
    #expect(found?.code == .limit && found?.path == "/context/pictures")
}

@Test func whatIsNotDrawnIsReported() throws {
    let plan = try ChartPlan(ChartRequest(selector: states, data: [["signal": "A", "time": 0, "state": "on"], ["signal": "A", "time": 2, "state": "off"]], context: ["unit": "s"]))
    #expect(plan.items.count == 1 && plan.table.rows.count == 2)
    #expect(plan.diagnostics.contains { $0.kind == .invisible && $0.message.contains("A off") })
}

/// Rules that a schema cannot say, with the place in the caller's own fields.
@Test func catalogueRulesAreChecked() throws {
    let cases: [(String, JSONValue, JSONValue, ChartIssue.Code, String)] = [
        (gauge, [["label": "a", "value": 5]], ["minimum": 0, "maximum": 4, "unit": "u"], .range, "/data/0/value"),
        (gauge, [["label": "a", "value": 4]], ["minimum": 4, "maximum": 4, "unit": "u"], .declaration, "/context/maximum"),
        (gauge, [["label": "a", "value": 1]], ["minimum": 0, "maximum": 4, "unit": "u", "zones": [["upTo": 3]]], .declaration, "/context/zones"),
        (rings, [["category": "a", "value": 3, "maximum": 2]], [:], .range, "/data/0/value"),
        (hierarchy, [["node": "a", "parent": "b"], ["node": "b", "parent": "a"]], ["unit": "u"], .reference, "/data/0/parent"),
        (hierarchy, [["node": "a", "parent": "z", "value": 1]], ["unit": "u"], .reference, "/data/0/parent"),
        (hierarchy, [["node": "a"]], ["unit": "u"], .incomplete, "/data/0/value"),
        (hierarchy, [["node": "a", "value": 1], ["node": "b", "parent": "a", "value": 1]], ["unit": "u"], .incomplete, "/data/0/value"),
        (states, [["signal": "a", "time": 1, "state": "x"], ["signal": "a", "time": 1, "state": "y"]], ["unit": "s", "end": 3], .duplicate, "/data/1/time"),
        (states, [["signal": "a", "time": 2, "state": "x"], ["signal": "a", "time": 1, "state": "y"]], ["unit": "s", "end": 3], .order, "/data/1/time"),
        (states, [["signal": "a", "time": 4, "state": "x"]], ["unit": "s", "end": 3], .range, "/data/0/time"),
        (states, [["signal": "a", "time": 0, "state": "x"], ["signal": "b", "time": 1, "state": "y"]], ["unit": "s", "end": 3], .incomplete, "/data/1/time"),
        (states, [["signal": "a", "time": 0, "state": "x"]], ["unit": "s"], .incomplete, "/context/end"),
        (events, [["period": "1", "event": "a"], ["period": "2", "event": "b"], ["period": "1", "event": "c"]], [:], .order, "/data/2/period"),
        (events, [["period": "1", "event": "a"], ["period": "1", "event": "a"]], [:], .duplicate, "/data/1/event"),
        (events, [["period": "1", "event": "a", "section": "s"], ["period": "2", "event": "b"]], [:], .incomplete, "/data/1/section"),
        ("graphs/network/arc-network", [["source": "a", "target": "z"]], ["nodeOrder": ["a", "b"]], .order, "/data/0/target"),
        ("graphs/network/directed-network", [["source": "a", "target": "a"]], [:], .unsupported, "/data/0/target"),
        ("indexed-series/area/rank-ribbon", [["series": "A", "x": 0, "value": 1], ["series": "B", "x": 0, "value": 1], ["series": "A", "x": 1, "value": 2]],
         ["unit": "u", "xUnit": "x"], .incomplete, "/data"),
        ("indexed-series/waterfall/waterfall-contributions", [["step": "a", "kind": "change", "value": 1], ["step": "b", "kind": "total", "value": 3]], ["unit": "u"], .reference, "/data/1/value"),
        ("indexed-series/waterfall/waterfall-contributions", [["step": "a", "kind": "change"], ["step": "b", "kind": "total"]], ["unit": "u"], .incomplete, "/data/0/value"),
        ("keyed-measures/marimekko/marimekko", [["group": "A", "component": "X", "value": 0], ["group": "B", "component": "X", "value": 1]], ["unit": "u"], .sum, "/data/0/value"),
        ("keyed-measures/unit/isotype-unit", [["category": "a", "value": 15]], ["unit": "u", "perSymbol": 10], .range, "/data/0/value"),
        ("keyed-measures/seat-layout/semicircular-seat-map", [["group": "a", "seats": 0]], ["unit": "seats"], .sum, "/data"),
        ("multivariate-observations/radar/radar-profile", [["series": "s", "axis": "z", "value": 0.4]], ["axisOrder": ["a", "b", "c"], "normalization": "share"], .order, "/data/0/axis"),
        ("trees/tree/cluster-dendrogram", [["node": "a"], ["node": "b"]], [:], .reference, "/data/1/parent"),
        ("trees/tree/cluster-dendrogram", [["node": "r"], ["node": "a", "parent": "b"], ["node": "b", "parent": "a"]], [:], .reference, "/data/1/parent"),
        // The error speaks about the format whose names the request uses.
        (states, [["trace": "a", "start": 0, "state": "x"]], ["unit": "s"], .schema, "/data/0"),
        (states, [["signal": "a", "time": 0]], ["unit": "s"], .schema, "/data/0"),
    ]
    for (selector, data, context, code, path) in cases {
        let found = issue(selector, data, context)
        #expect(found?.code == code && found?.path == path, "\(selector): \(String(describing: found))")
    }
    #expect(issue(states, [["trace": "a", "start": 0, "state": "x"]], ["unit": "s"])?.message == "missing field 'end'")
    var request = try catalogueExample(pictures)
    request.data = [["x": 1, "y": 1, "asset": "zebra"]]
    #expect(throws: ChartIssue.self) { try ChartPlan(request) }
}

@Test func textRulesOfTheContracts() throws {
    let line: JSONValue = ["type": "string", "maxLength": 3, "pattern": "^[^\\r\\n]+$"]
    func accepts(_ text: String) -> Bool { (try? SchemaValidator.validate(.string(text), line, path: "/")) != nil }
    #expect(accepts("abc") && accepts("äöü"))
    #expect(!accepts("abcd") && !accepts("a\n") && !accepts("a\nb") && !accepts(""))
    #expect(throws: ChartIssue.self) { try SchemaValidator.validate([1, 2, 3], ["type": "array", "maxItems": 2], path: "/") }
}

/// The first chart may belong to a task that is cancelled while the catalogue is read.
@Test func aCancelledFirstReadIsRepeated() async throws {
    let value = LoadedOnce { () throws -> Int in
        try Task.checkCancellation()
        return 7
    }
    let first = Task {
        while !Task.isCancelled { await Task.yield() }
        return try value.get()
    }
    first.cancel()
    await #expect(throws: CancellationError.self) { try await first.value }
    #expect(try value.get() == 7)
}
