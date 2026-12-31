// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
@testable import ChartGraphicsScene
import ChartGraphicsStyles
import enum DesignTokensCore.DiagramProfile
import DiagramKit
import Testing

private let single = "keyed-measures/bar/vertical-category-column", grouped = "keyed-measures/bar/grouped-column"

private func columns(_ values: [(String, Double)], valueBreak: JSONValue? = nil, interaction: JSONValue? = nil) -> ChartRequest {
    ChartRequest(selector: single, data: .array(values.map { ["category": .string($0.0), "value": .number($0.1)] }),
                 context: ["unit": "euros", "categoryOrder": .array(values.map { .string($0.0) })], valueBreak: valueBreak, interaction: interaction)
}
private func groups(_ values: [[Double]] = [[100, 60], [125, 80]], parameters: JSONValue = [:], annotations: JSONValue? = nil, interaction: JSONValue? = nil, reversed: Bool = false) -> ChartRequest {
    let years = ["2024", "2025"], channels = ["Direct", "Partner"]
    let rows = zip(years, values).flatMap { year, own in zip(channels, own).map { ["category": .string(year), "segment": .string($0), "value": .number($1)] as JSONValue } }
    return ChartRequest(selector: grouped, data: .array(reversed ? rows.reversed() : rows),
                        context: ["unit": "euros", "categoryOrder": .array(years.map { .string($0) }), "segmentOrder": .array(channels.map { .string($0) })],
                        parameters: parameters, annotations: annotations, interaction: interaction)
}
private let change: JSONValue = ["kind": "change", "from": ["category": "2024", "segment": "Direct"], "to": ["category": "2025", "segment": "Direct"], "show": "percent"]

/// Every character is half as wide as the text is high.
private func scene(_ request: ChartRequest, _ size: SceneSize = .init(width: 480, height: 270), _ finish: ChartFinish = .refined, profile: DiagramProfile = .rounded, keys: Bool = false) throws -> DiagramScene {
    let theme = try ChartTheme(profile: profile, context: .standard)
    let faces = try ChartTypefaces(theme) { _, size in ChartFontMetrics(ascent: size, descent: size / 4) { Double($0.count) * size / 2 } }
    return try DiagramScene(ChartPlan(request), theme: theme, typefaces: faces, size: size, options: .init(finish: finish, redundancyKeys: keys))
}

private func texts(_ scene: DiagramScene) -> [SceneText] { scene.nodes.compactMap { if case .text(let text) = $0 { text } else { nil } } }
private func box(_ text: SceneText) -> SceneRect {
    let left = switch text.anchor { case .left: text.position.x; case .center: text.position.x - text.width / 2; case .right: text.position.x - text.width }
    return text.rotation == 90 ? SceneRect(x: text.position.x, y: text.position.y, width: text.size * 0.7, height: text.width)
        : SceneRect(x: left, y: text.position.y - text.size * 0.7, width: text.width, height: text.size * 0.7)
}
/// The filled shape of an element.
private func mark(_ scene: DiagramScene, _ keys: String...) -> SceneRect? {
    for case .shape(let shape) in scene.nodes where shape.element == .init("mark", keys: keys) { if case .rect(let box, _) = shape.outline { return box } }
    return nil
}

@Test func columnsHaveTheLengthOfTheirValues() throws {
    for finish in [ChartFinish.refined, .plain] {
        let drawn = try scene(columns([("A", 10), ("B", 20), ("C", -5), ("D", 0)]), .init(width: 480, height: 270), finish)
        let a = try #require(mark(drawn, "A")), b = try #require(mark(drawn, "B")), c = try #require(mark(drawn, "C")), d = try #require(mark(drawn, "D"))
        #expect(abs(b.height - 2 * a.height) < 1e-9 && abs(a.height - 2 * c.height) < 1e-9 && d.height == 0)
        // All stand on zero, and the negative one hangs from it.
        #expect(abs(a.maxY - b.maxY) < 1e-9 && abs(c.y - a.maxY) < 1e-9)
        #expect(abs(a.width - b.width) < 1e-9 && a.maxX < b.x && b.maxX < c.x)
    }
}

@Test func groupsStandBesideEachOther() throws {
    let drawn = try scene(groups()), sideways = try scene(groups(parameters: ["orientation": "horizontal"]))
    let a = try #require(mark(drawn, "2024", "Direct")), b = try #require(mark(drawn, "2024", "Partner")), c = try #require(mark(drawn, "2025", "Direct"))
    #expect(a.maxX < b.x && b.maxX < c.x && c.x - b.maxX > b.x - a.maxX)
    #expect(abs(c.height / a.height - 1.25) < 1e-9)
    let d = try #require(mark(sideways, "2024", "Direct")), e = try #require(mark(sideways, "2025", "Direct"))
    #expect(abs(e.width / d.width - 1.25) < 1e-9 && d.maxY < e.y && d.x == e.x)
}

@Test func elementsAreNamedByTheData() throws {
    let drawn = try scene(groups(annotations: [change])), marks = drawn.elements.filter { $0.role == "mark" }
    #expect(marks.map(\.id.keys) == [["2024", "Direct"], ["2024", "Partner"], ["2025", "Direct"], ["2025", "Partner"]])
    #expect(marks.map(\.label).first == "2024, Direct" && marks.map(\.value).first == "100 euros")
    // Another order of the rows and other values change no ID and no order.
    #expect(try scene(groups([[1, 2], [3, 4]], annotations: [change], reversed: true)).elements.map(\.id) == drawn.elements.map(\.id))
    let arrow = try #require(drawn.elements.first { $0.role == "change" }), legend = try #require(drawn[.init("legend", "Direct")])
    #expect(arrow.id.keys == ["2024", "Direct", "2025", "Direct"] && arrow.value == "+25\u{A0}%")
    #expect(arrow.related == legend.related && legend.related == [marks[0].id, marks[2].id])
    #expect(Set(drawn.elements.map(\.id)).count == drawn.elements.count)
    // The number at a bar belongs to it.
    #expect(texts(drawn).first { $0.string == "80" }?.element == .init("mark", "2025", "Partner"))
}

@Test func theEmptyPartOfAColumnFindsItsMark() throws {
    let drawn = try scene(columns([("A", 1), ("B", 100)])), a = try #require(mark(drawn, "A")), tester = SceneHitTester(drawn)
    #expect(tester.element(at: .init(x: a.center.x, y: a.y - 80)) == .init("mark", "A"))
}

@Test func hintsComeFromTheDefinition() throws {
    let hints: JSONValue = ["hints": [["at": ["category": "2025"], "text": "New shop"], ["at": ["category": "2025", "segment": "Partner"], "text": ""], ["at": ["value": 60], "text": "Sixty"]]]
    for reversed in [false, true] {
        let drawn = try scene(groups(interaction: hints, reversed: reversed))
        #expect(drawn[.init("mark", "2025", "Direct")]?.pointerText == "New shop")
        #expect(drawn[.init("mark", "2025", "Partner")]?.pointerText == nil)
        #expect(drawn[.init("mark", "2024", "Partner")]?.pointerText == "Sixty")
        #expect(drawn[.init("mark", "2024", "Direct")]?.pointerText == "2024, Direct\n100 euros")
        #expect(drawn.svg().contains("<title>New shop</title>"))
    }
    // A cut axis moves the marks and keeps their texts.
    let cut = try scene(columns([("A", 10), ("B", 5000), ("C", 20)], valueBreak: "auto", interaction: ["hints": [["at": ["category": "B"], "text": "Large"]]]))
    #expect(cut[.init("mark", "B")]?.hint == "Large" && cut[.init("mark", "B")]?.value == "5000 euros")
}

@Test func labelsNeverCoverEachOther() throws {
    let long = ["Mecklenburg-Vorpommern", "Baden-Württemberg", "Nordrhein-Westfalen", "Schleswig-Holstein"], many = (1...40).map { ("Region \($0)", Double($0 * 37 % 101)) }
    let requests = [columns(long.enumerated().map { ($1, Double($0 + 1) * 1e6) }), columns(many), columns((1...31).map { (String($0), Double($0)) }), columns([("A", 1)]), groups(), groups(parameters: ["orientation": "horizontal"])]
    for (i, request) in requests.enumerated() {
        for size in [SceneSize(width: 200, height: 160), .init(width: 480, height: 270), .init(width: 1000, height: 300)] {
            for (finish, profile) in [(ChartFinish.refined, DiagramProfile.rounded), (.plain, .v1)] {
                let boxes = try texts(scene(request, size, finish, profile: profile)).map { ($0.string, box($0)) }
                for (j, one) in boxes.enumerated() {
                    #expect(one.1.x >= -0.01 && one.1.maxX <= size.width + 0.01 && one.1.maxY <= size.height + 0.01, "\(i) \(size): \(one.0) leaves the drawing")
                    for other in boxes[..<j] {
                        let apart = one.1.maxX <= other.1.x + 0.01 || other.1.maxX <= one.1.x + 0.01 || one.1.maxY <= other.1.y + 0.01 || other.1.maxY <= one.1.y + 0.01
                        #expect(apart, "\(i) \(size) \(finish == .plain ? "plain" : "refined"): \(one.0) covers \(other.0)")
                    }
                }
            }
        }
    }
}

@Test func namesGetSmallerBeforeTheyLoseTheirEnd() throws {
    let names = ["Baden-Baden", "Nordrhein-Westfalen", "Sachsen"], rows = names.flatMap { name in ["A", "B"].map { ["category": .string(name), "segment": .string($0), "value": 5] as JSONValue } }
    let request = ChartRequest(selector: grouped, data: .array(rows), context: ["unit": "euros", "categoryOrder": .array(names.map { .string($0) }), "segmentOrder": ["A", "B"]], parameters: ["orientation": "horizontal"])
    func drawn(_ height: Double) throws -> [SceneText] { try texts(scene(request, .init(width: 240, height: height))).filter { $0.element == nil && $0.anchor == .right } }
    let small = try drawn(175), large = try drawn(270)
    #expect(!small.isEmpty && !small.contains { $0.string.contains("…") } && Set(small.map(\.size)).count == 1)
    #expect(try #require(small.first).size < #require(large.first).size)
}

@Test func lettersStandInTheMarks() throws {
    let drawn = try scene(groups(), .init(width: 480, height: 270), .plain, keys: true), keyed = try ChartPlan(groups()).legend.compactMap(\.key)
    // Once in the legend and once in each of two bars.
    for key in keyed { #expect(texts(drawn).count { $0.string == key } == 3) }
}

@Test func unknownChartsAreRefused() throws {
    #expect(throws: ChartSceneError.unsupported("'keyed-measures/bar/horizontal-ranked-bar' has no scene yet")) { try scene(.example("keyed-measures/bar/horizontal-ranked-bar")) }
    var table = groups()
    table.dataTable = true
    #expect(throws: ChartSceneError.unsupported("a data table has no scene yet")) { try scene(table) }
    #expect(throws: ChartSceneError.invalidSize) { try scene(groups(), .init(width: 0, height: 100)) }
}

@Test func patternsAndGradientsReachTheScene() throws {
    let theme = try ChartTheme(profile: .rounded, context: .standard), plan = try ChartPlan(groups())
    let faces = try ChartTypefaces(theme) { _, size in ChartFontMetrics(ascent: size, descent: size / 4) { Double($0.count) * size / 2 } }
    let drawn = try DiagramScene(plan, theme: theme, typefaces: faces, size: .init(width: 480, height: 270))
    let bars = drawn.nodes.compactMap { node -> SceneShape? in if case .shape(let shape) = node, shape.element?.kind == "mark" { shape } else { nil } }
    // The gradient runs from the upper to the lower end of its own bar.
    for bar in bars {
        guard case .linear(let from, let to, let stops)? = bar.fill, case .rect(let box, _) = bar.outline else { Issue.record("no gradient"); continue }
        #expect(from.y == box.y && to.y == box.maxY && stops.count == 9)
    }
}
