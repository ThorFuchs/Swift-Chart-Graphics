// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
@testable import ChartGraphicsScene
import ChartGraphicsStyles
import enum DesignTokensCore.DiagramProfile
import DiagramKit
import Foundation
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
private func scene(_ request: ChartRequest, _ size: SceneSize = .init(width: 480, height: 270), _ finish: ChartFinish = .refined, profile: DiagramProfile = .rounded, keys: Bool = false, values: ValuePlacement? = nil, grid: GridDensity? = nil) throws -> DiagramScene {
    var style = ChartStyle()
    (style.values, style.grid) = (values, grid)
    let theme = try ChartTheme(profile: profile, context: .standard).styled(style)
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
private func mark(_ scene: DiagramScene, _ keys: String...) -> SceneRect? { mark(scene, keys) }
private func mark(_ scene: DiagramScene, _ keys: [String]) -> SceneRect? {
    for case .shape(let shape) in scene.nodes where shape.element == .init("mark", keys: keys) {
        switch shape.outline {
        case .rect(let box, _), .ellipse(let box): return box
        case .path(let commands):
            let ends = commands.compactMap { switch $0 { case .move(let p), .line(let p), .curve(_, _, to: let p): p; case .close: nil } }, xs = ends.map(\.x), ys = ends.map(\.y)
            guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max() else { return nil }
            return SceneRect(x: left, y: top, width: right - left, height: bottom - top)
        }
    }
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
            for (finish, profile, values, grid) in [(ChartFinish.refined, DiagramProfile.rounded, ValuePlacement?.none, GridDensity?.none), (.plain, .v1, nil, nil), (.refined, .rounded, .insideEnd, .fine), (.refined, .rounded, .outsideEnd, .normal), (.refined, .rounded, .insideStart, nil), (.refined, .rounded, .center, .hidden)] {
                let boxes = try texts(scene(request, size, finish, profile: profile, values: values, grid: grid)).map { ($0.string, box($0)) }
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
    let small = try drawn(160), large = try drawn(270)
    #expect(!small.isEmpty && !small.contains { $0.string.contains("…") } && Set(small.map(\.size)).count == 1)
    #expect(try #require(small.first).size < #require(large.first).size)
}

@Test func lettersStandInTheMarks() throws {
    let drawn = try scene(groups(), .init(width: 480, height: 270), .plain, keys: true), keyed = try ChartPlan(groups()).legend.compactMap(\.key)
    // Once in the legend and once in each of two bars.
    for key in keyed { #expect(texts(drawn).count { $0.string == key } == 3) }
}

@Test func whatCannotBeDrawnIsRefused() throws {
    #expect(throws: ChartSceneError.invalidSize) { try scene(groups(), .init(width: 0, height: 100)) }
    let request = try ChartRequest.example("multivariate-observations/scatter/image-scatter"), plan = try ChartPlan(request)
    let name = try #require(plan.assets.sorted().first)
    #expect(throws: ChartSceneError.missingPicture(name)) { try scene(request) }
}

@Test func patternsAndGradientsReachTheScene() throws {
    let theme = try ChartTheme(profile: .rounded, context: .standard), plan = try ChartPlan(groups())
    let faces = try ChartTypefaces(theme) { _, size in ChartFontMetrics(ascent: size, descent: size / 4) { Double($0.count) * size / 2 } }
    let drawn = try DiagramScene(plan, theme: theme, typefaces: faces, size: .init(width: 480, height: 270))
    let bars = drawn.nodes.compactMap { node -> SceneShape? in if case .shape(let shape) = node, shape.element?.kind == "mark" { shape } else { nil } }
    // The gradient runs from the upper to the lower end of its own bar.
    for bar in bars {
        guard case .linear(let from, let to, let stops)? = bar.fill, let element = bar.element, let box = mark(drawn, element.keys) else { Issue.record("no gradient"); continue }
        // Like `Color.gradient`, it reaches the colour at 70 % of the height.
        #expect(abs(from.y - box.y) < 1e-9 && abs(to.y - box.maxY) < 1e-9 && stops.map(\.offset) == [0, 0.7, 1])
        #expect(stops[0].color != stops[1].color && stops[1].color == stops[2].color)
    }
}

/// Measured in the vectors that Swift Charts draws on macOS 27.
@Test func columnsHaveTheMeasuresOfSwiftCharts() throws {
    let drawn = try scene(groups([[100, 60], [125, 80]])), a = try #require(mark(drawn, "2024", "Direct")), b = try #require(mark(drawn, "2024", "Partner")), c = try #require(mark(drawn, "2025", "Direct"))
    // A group takes 70 % of its category, and a bar 70 % of its share.
    let category = c.x - a.x
    #expect(abs(a.width - category * 0.7 / 2 * 0.7) < 1e-9 && abs(b.x - a.x - category * 0.35) < 1e-9)
    // Corners of 2 points begin 3.06 before the edge, at the upper end only.
    guard case .shape(let bar)? = drawn.nodes.first(where: { if case .shape(let shape) = $0 { shape.element == .init("mark", "2024", "Direct") } else { false } }), case .path(let steps) = bar.outline,
          case .move(let start)? = steps.first else { Issue.record("no outline"); return }
    #expect(abs(start.x - a.x) < 1e-9 && abs(start.y - a.y - 3.05733) < 1e-5)
    #expect(steps.count { if case .curve = $0 { true } else { false } } == 6)
    // Lines lie behind the marks.
    let firstMark = try #require(drawn.nodes.firstIndex { if case .shape(let shape) = $0 { shape.element?.kind == "mark" } else { false } })
    let lines = drawn.nodes.enumerated().compactMap { i, node -> (Int, Double)? in if case .shape(let shape) = node, shape.fill == nil, let stroke = shape.stroke { (i, stroke.width) } else { nil } }
    #expect(!lines.isEmpty && lines.allSatisfy { $0.0 < firstMark && $0.1 == 0.5 })
    // The legend stands below the names, and both are 11 points high.
    let name = try #require(texts(drawn).first { $0.string == "2024" }), entry = try #require(texts(drawn).first { $0.string == "Partner" })
    #expect(entry.position.y > name.position.y && name.size == 11 && entry.size == 11)
}

@Test func numbersOfAnAxisStandOnTheRight() throws {
    let drawn = try scene(columns((1...30).map { ("Region \($0)", Double($0)) })), last = try #require(mark(drawn, "Region 30"))
    let numbers = texts(drawn).filter { Double($0.string) != nil }
    #expect(numbers.count > 2 && numbers.allSatisfy { box($0).x > last.maxX })
}

@Test func theStyleOfAHostWins() throws {
    var style = ChartStyle()
    (style.radius, style.lift, style.lineWidth) = (0, 0, 2)
    let theme = try ChartTheme(profile: .rounded, context: .standard).styled(style)
    let faces = try ChartTypefaces(theme) { _, size in ChartFontMetrics(ascent: size, descent: size / 4) { Double($0.count) * size / 2 } }
    let drawn = try DiagramScene(ChartPlan(groups()), theme: theme, typefaces: faces, size: .init(width: 480, height: 270))
    for case .shape(let shape) in drawn.nodes where shape.element?.kind == "mark" {
        guard case .rect(_, let corners) = shape.outline, case .color? = shape.fill else { Issue.record("not plain"); continue }
        #expect(corners == .init(0))
    }
    #expect(drawn.nodes.contains { if case .shape(let shape) = $0 { shape.element == nil && shape.stroke?.width == theme.strokeWidthPoints } else { false } })
}

@Test func gradientsAreCloseToThoseOfSwiftUI() {
    func rgb(_ hex: Int) -> ChartRGB { .init(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
    // The colour, and the changed end that macOS 27 draws.
    for (color, end) in [(0x0088FF, 0x2EA9FF), (0x34C759, 0x62DD81), (0xFF8D28, 0xFFAD58), (0xCB30E0, 0xE85DFB), (0xFF383C, 0xFF6367), (0x00D2E0, 0x35E6F1), (0x8E8E93, 0xB0B0B4), (0x1E3A5F, 0x476285), (0, 0x333333), (0xF5F5F5, 0xDDDDDD), (0xFFCC00, 0xEFB800)] {
        let stops = ChartColors.systemGradient(rgb(color)), drawn = color == 0xF5F5F5 || color == 0xFFCC00 ? stops[2].color : stops[0].color
        for (a, b) in zip([drawn.red, drawn.green, drawn.blue], [rgb(end).red, rgb(end).green, rgb(end).blue]) { #expect(abs(a - b) * 255 <= 10.5, "\(String(color, radix: 16))") }
    }
}

/// The lines without an element, from edge to edge of the plot, by their opacity.
private func lines(_ scene: DiagramScene) -> [UInt8: Int] {
    scene.nodes.reduce(into: [:]) { out, node in
        if case .shape(let shape) = node, shape.element == nil, shape.fill == nil, let color = shape.stroke?.color, case .path(let steps) = shape.outline { out[color.alpha, default: 0] += steps.count { if case .move = $0 { true } else { false } } }
    }
}

@Test(arguments: [false, true]) func aStyleChoosesThePlaceOfTheValues(horizontal: Bool) throws {
    let request = groups([[100, 60], [-125, 80]], parameters: horizontal ? ["orientation": "horizontal"] : [:])
    for placement in ValuePlacement.allCases {
        let drawn = try scene(request, values: placement)
        for (keys, text, value) in [(["2024", "Direct"], "100", 100.0), (["2025", "Direct"], "−125", -125), (["2025", "Partner"], "80", 80)] {
            let bar = try #require(mark(drawn, keys)), number = texts(drawn).first { $0.string == text && $0.element == .init("mark", keys: keys) }
            guard placement != .hidden else { #expect(number == nil); continue }
            let own = box(try #require(number)), middle = horizontal ? own.x + own.width / 2 : own.y + own.height / 2
            // From 0 at the baseline to 1 at the end of the bar, whatever its direction.
            let place = horizontal ? (middle - bar.x) / bar.width : (bar.maxY - middle) / bar.height, along = value < 0 ? 1 - place : place
            switch placement {
            case .outsideEnd: #expect(along > 1)
            case .insideEnd: #expect(along > 0.6 && along < 1)
            case .center: #expect(abs(along - 0.5) < 0.06)
            case .insideStart: #expect(along > 0 && along < 0.4)
            case .hidden: break
            }
        }
    }
}

@Test func aShortColumnHasItsNumberOutside() throws {
    for placement in [ValuePlacement.insideEnd, .center, .insideStart] {
        let drawn = try scene(columns([("A", 100), ("B", 2), ("C", 0)]), values: placement)
        func isInside(_ name: String, _ text: String) throws -> Bool {
            let bar = try #require(mark(drawn, name)), number = box(try #require(texts(drawn).first { $0.string == text && $0.element != nil || $0.string == text && abs($0.position.x - bar.x - bar.width / 2) < 1 }))
            return number.y >= bar.y && number.maxY <= bar.maxY
        }
        #expect(try isInside("A", "100") && !isInside("B", "2") && !isInside("C", "0"))
    }
    // Numbers that are wider than a column all stand over the columns.
    let wide = try scene(columns([("A", 1234.5), ("B", 2345.5), ("C", 3456.5), ("D", 4567.5)]), .init(width: 230, height: 200), values: .center)
    for (name, text) in [("A", "1234.5"), ("D", "4567.5")] { #expect(try box(#require(texts(wide).first { $0.string == text })).maxY < #require(mark(wide, name)).y) }
}

@Test func aStyleChoosesTheGrid() throws {
    func drawn(_ grid: GridDensity?, _ values: ValuePlacement? = nil) throws -> [UInt8: Int] { try lines(scene(columns([("A", 27), ("B", 18), ("C", 34)]), values: values, grid: grid)) }
    // 26 % and half of it. Without a grid only the baseline is left.
    let strong: UInt8 = 66, weak: UInt8 = 33
    #expect(try drawn(nil) == [strong: 1] && drawn(.hidden) == [strong: 1] && drawn(nil, .hidden) == [strong: 5])
    #expect(try drawn(.coarse) == [strong: 3] && drawn(.normal) == [strong: 5])
    #expect(try drawn(.fine) == [strong: 5, weak: 4] && drawn(.ultraFine) == [strong: 5, weak: 16])
    // The grid and the numbers stand together when both are asked for, and the numbers of the axis go only with both.
    let both = try texts(scene(columns([("A", 27), ("B", 18), ("C", 34)]), values: .outsideEnd, grid: .normal)).map(\.string)
    #expect(both.contains("27") && both.contains("30"))
    #expect(try !texts(scene(columns([("A", 27), ("B", 18), ("C", 34)]), values: .hidden, grid: .hidden)).contains { Double($0.string) != nil })
}

@Test func aDataTableReplacesNumbersGridAndLegend() throws {
    var request = groups()
    request.dataTable = true
    let size = SceneSize(width: 480, height: 270), drawn = try scene(request, size), all = texts(drawn).map(\.string)
    for text in ["100", "60", "125", "80", "Direct", "Partner", "2024", "2025"] { #expect(all.count { $0 == text } == 1, "\(text)") }
    // Every number stands under its group and below the plot.
    for year in ["2024", "2025"] {
        let first = try #require(mark(drawn, year, "Direct")), last = try #require(mark(drawn, year, "Partner")), name = try #require(texts(drawn).first { $0.string == year })
        #expect(abs(name.position.x - (first.x + last.maxX) / 2) < 1 && box(name).y > first.maxY)
    }
    // A style that asks for them gets them beside the table.
    #expect(try texts(scene(request, size, values: .insideEnd)).count { $0.string == "100" } == 2)
    #expect(try texts(scene(request, size, grid: .normal)).contains { $0.string == "150" })
    #expect(throws: ChartSceneError.self) { try scene(request, .init(width: 90, height: 90)) }
    do { _ = try scene(request, .init(width: 90, height: 90)) } catch ChartSceneError.dataTableNeeds(let needed) { #expect(throws: Never.self) { try scene(request, needed) } }
}

private func stack(_ values: [[Double]], _ selector: String = "stacked-absolute-column") -> ChartRequest {
    let names = ["North", "South"], parts = ["Direct", "Partner"]
    let rows = zip(names, values).flatMap { name, own in zip(parts, own).map { ["category": .string(name), "segment": .string($0), "value": .number($1)] as JSONValue } }
    return ChartRequest(selector: "keyed-measures/bar/" + selector, data: .array(rows),
                        context: ["unit": "euros", "categoryOrder": .array(names.map { .string($0) }), "segmentOrder": .array(parts.map { .string($0) })])
}

@Test func piecesOfAStackStandOnEachOther() throws {
    let drawn = try scene(stack([[30, 10], [20, 40]]), values: .hidden)
    let low = try #require(mark(drawn, "North", "Direct")), high = try #require(mark(drawn, "North", "Partner")), other = try #require(mark(drawn, "South", "Partner"))
    // Without a gap the pieces reach a point under each other at most, so no background shines through.
    #expect(high.maxY >= low.y && high.maxY - low.y <= 2 && low.x == high.x && low.width == high.width)
    // 40 of the south is as long as the whole north.
    #expect(abs(other.height - (low.maxY - high.y)) <= 2)
    // By category, and within it by segment.
    let marks = drawn.elements.filter { $0.role == "mark" }
    #expect(marks.map(\.id.keys) == [["North", "Direct"], ["North", "Partner"], ["South", "Direct"], ["South", "Partner"]])
    #expect(marks.map(\.value) == ["30 euros", "10 euros", "20 euros", "40 euros"])
}

@Test func piecesOfAStackGetTheirNumbersInside() throws {
    let wide = Set(try texts(scene(stack([[30, 10], [20, 41]]), values: .center)).map(\.string))
    #expect(wide.isSuperset(of: ["30", "10", "20", "41", "40", "61"]))
    // A piece without room for its number keeps the axis.
    let tight = Set(try texts(scene(stack([[300, 1], [200, 410]]), values: .center)).map(\.string))
    #expect(tight.isSuperset(of: ["300", "200", "410", "301", "610", "0"]) && !tight.contains("1"))
}

/// An example with a picture of one pixel for every name.
private func example(_ selector: String, _ size: SceneSize = .init(width: 480, height: 270), _ finish: ChartFinish = .refined) throws -> DiagramScene {
    let plan = try ChartPlan(ChartRequest.example(selector)), theme = try ChartTheme(profile: .rounded, context: .standard)
    let faces = try ChartTypefaces(theme) { _, size in ChartFontMetrics(ascent: size, descent: size / 4) { Double($0.count) * size / 2 } }
    return try DiagramScene(plan, theme: theme, typefaces: faces, size: size, options: .init(finish: finish), pictures: Dictionary(uniqueKeysWithValues: plan.assets.map { ($0, ScenePicture(png: pixel)) }))
}
private func selector(_ name: String) throws -> String { try #require(DiagramScene.chartProfiles.first { $0.hasSuffix("/" + name) }) }
private let pixel: [UInt8] = Array(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC") ?? Data())

@Test(arguments: try DiagramScene.chartProfiles.sorted()) func everyExampleHasNamedMarks(selector: String) throws {
    for finish in [ChartFinish.refined, .plain] {
        let drawn = try example(selector, .init(width: 480, height: 270), finish)
        let marks = drawn.elements.filter { $0.role == "mark" }
        #expect(!marks.isEmpty && Set(drawn.elements.map(\.id)).count == drawn.elements.count)
        #expect(marks.allSatisfy { !$0.label.isEmpty })
        // Every node belongs to an element that exists, and every relation leads to one.
        let known = Set(drawn.elements.map(\.id))
        #expect(drawn.elements.flatMap(\.related).allSatisfy(known.contains))
    }
}

@Test func namesAtTheEndsOfLinesReplaceTheLegend() throws {
    let drawn = try example(selector("numeric-multiseries-line")), line = try #require(drawn[.init("series", "Slate")])
    #expect(line.role == "series" && line.related.count == 3 && line.related.allSatisfy { $0.keys.contains("Slate") })
    #expect(!drawn.elements.contains { $0.role == "legend" } && texts(drawn).count { $0.string == "Slate" } == 1)
    // The numbers of the axis make room for the names on the right.
    let name = try #require(texts(drawn).first { $0.string == "Slate" }), numbers = texts(drawn).filter { Double($0.string) != nil && $0.anchor == .right }
    #expect(!numbers.isEmpty && numbers.allSatisfy { box($0).maxX < box(name).x })
}

@Test func symbolsLeaveTheNumbersOfAnAxisFree() throws {
    for name in ["numeric-line", "zero-baseline-area", "rank-bump-series", "xy-scatter", "connected-scatter"] {
        let drawn = try example(selector(name), .init(width: 300, height: 220)), numbers = texts(drawn).filter { $0.element == nil && Double($0.string) != nil }.map(box)
        let symbols = drawn.nodes.compactMap { node -> SceneRect? in if case .shape(let shape) = node, case .ellipse(let box) = shape.outline, shape.fill != nil { box } else { nil } }
        #expect(!numbers.isEmpty && !symbols.isEmpty, "\(name)")
        for symbol in symbols {
            for number in numbers { #expect(symbol.maxX <= number.x || number.maxX <= symbol.x || symbol.maxY <= number.y || number.maxY <= symbol.y, "\(name)") }
        }
    }
}

/// The bounds of the first outline with this data key.
private func outline(_ scene: DiagramScene, _ key: String) -> SceneRect? {
    for case .shape(let shape) in scene.nodes where shape.element?.keys.contains(key) == true {
        guard case .path(let steps) = shape.outline else { continue }
        let ends = steps.compactMap { step -> ScenePoint? in switch step { case .move(let p), .line(let p): p; default: nil } }, xs = ends.map(\.x), ys = ends.map(\.y)
        guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max() else { continue }
        return SceneRect(x: left, y: top, width: right - left, height: bottom - top)
    }
    return nil
}

@Test func equalUnitsHaveEqualLengths() throws {
    for size in [SceneSize(width: 480, height: 270), .init(width: 260, height: 400)] {
        let drawn = try example(selector("group-convex-hull"), size), marks = drawn.elements.filter { $0.role == "mark" }
        #expect(!marks.isEmpty)
        // Both triangles are two units wide and two units high.
        for name in ["A", "B"] {
            let shape = try #require(outline(drawn, name))
            #expect(abs(shape.width / shape.height - 1) < 0.02)
        }
    }
}

@Test func colourScalesSayTheirEnds() throws {
    let drawn = try example(selector("categorical-heatmap"))
    #expect(Set(texts(drawn).map(\.string)).isSuperset(of: ["2", "8", "declared-common-unit"]))
}

@Test func picturesComeFromTheRequest() throws {
    let uri = "data:image/png;base64," + Data(pixel).base64EncodedString()
    func request(_ image: String) -> ChartRequest { ChartRequest(selector: "x", data: [], context: ["pictures": [["picture": "a", "image": .string(image)]]]) }
    #expect(try ScenePicture.pictures(in: request(uri))["a"]?.pixelSize == .init(width: 1, height: 1))
    #expect(throws: ChartIssue.self) { try ScenePicture.pictures(in: request("https://example.org/a.png")) }
    // The size stands in the head of the file, so a picture that is too large is never decoded.
    var large = Array(pixel)
    large.replaceSubrange(16..<20, with: [0, 0, 0x10, 0x01])
    let error = #expect(throws: ChartIssue.self) { try ScenePicture.pictures(in: request("data:image/png;base64," + Data(large).base64EncodedString())) }
    #expect(error?.code == .limit)
}

@Test func theLegendHasTheSymbolsOfTheMarks() throws {
    let drawn = try example(selector("radar-profile"))
    func isRound(_ name: String) -> [Bool] {
        drawn.nodes.compactMap { if case .shape(let shape) = $0, shape.element == .init("legend", name) { if case .ellipse = shape.outline { true } else { false } } else { nil } }
    }
    #expect(isRound("A") == [true] && isRound("B") == [false])
}

@Test func smallRingsKeepTheirNames() throws {
    let drawn = try example(selector("concentric-progress-rings"), .init(width: 240, height: 180)), names = texts(drawn).filter { $0.string.hasSuffix("%") }
    #expect(names.count == 4 && Set(names.map(\.size)).count == 1)
}

@Test func columnsInAStripOfTheirOwnHaveABaseline() throws {
    let drawn = try example(selector("price-with-volume")), name = try #require(texts(drawn).first { $0.string == "D1" })
    let low = drawn.nodes.compactMap { node -> Double? in
        guard case .shape(let shape) = node, shape.element == nil, shape.stroke?.width == 0.5, case .path(let steps) = shape.outline, case .move(let start)? = steps.first, case .line(let end)? = steps.last, start.y == end.y else { return nil }
        return start.y
    }.max()
    #expect(try box(name).y - #require(low) < 12)
}
