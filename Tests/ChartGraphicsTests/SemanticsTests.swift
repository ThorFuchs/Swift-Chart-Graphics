// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
import Foundation
import Testing

/// Expected values are worked out by hand from the contract examples, not taken from the planner.
private struct Marks {
    var bars: [Layer.Bar] = [], cells: [Layer.Cell] = [], blocks: [Layer.Block] = [], lines: [Layer.Line] = [], areas: [Layer.Area] = []
    var points: [Layer.Point] = [], sectors: [Layer.Sector] = [], shapes: [Layer.Shape] = [], arrows: [Layer.Arrow] = []
    var labels: [Layer.Label] = []

    init(_ selector: String, _ change: (inout ChartRequest) -> Void = { _ in }) throws {
        var request = try ChartRequest.example(selector)
        change(&request)
        for layer in try ChartPlan(request).panels.flatMap(\.layers) {
            switch layer {
            case .bars(let new, _): bars += new
            case .cells(let new): cells += new
            case .blocks(let new): blocks += new
            case .lines(let new): lines += new
            case .areas(let new): areas += new
            case .points(let new): points += new
            case .sectors(let new): sectors += new
            case .shapes(let new): shapes += new
            case .arrows(let new): arrows += new
            case .labels(let new): labels += new
            case .rules, .images: break
            }
        }
    }
}

private func close(_ a: [Double], _ b: [Double]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) < 1e-9 } }
private func numbers(_ values: [PlanValue]) -> [Double] { values.compactMap { if case .number(let v) = $0 { v } else { nil } } }

@Test func sharesFillTheWhole() throws {
    let marks = try Marks("keyed-measures/bar/stacked-proportion-column")
    let north = marks.bars.filter { $0.category == "North" }.sorted { $0.start < $1.start }
    #expect(close(north.flatMap { [$0.start, $0.end] }, [0, 14.0 / 23, 14.0 / 23, 1]))
    let pie = try Marks("keyed-measures/composition/radial-part-to-whole")
    #expect(pie.sectors.first?.start == 0 && pie.sectors.last?.end == 1)
}

@Test func signedStacksSplitAtZero() throws {
    let a = try Marks("keyed-measures/bar/diverging-stacked-bar").bars.filter { $0.category == "A" }.sorted { min($0.start, $0.end) < min($1.start, $1.end) }
    #expect(close(a.flatMap { [min($0.start, $0.end), max($0.start, $0.end)] }, [-2, 0, 0, 4]))
}

@Test func quartilesFollowR7AndTukey() throws {
    let marks = try Marks("sample-populations/box/grouped-sample-boxplot")
    #expect(close(marks.bars.flatMap { [min($0.start, $0.end), max($0.start, $0.end)] }, [5.5, 12, 7.5, 11.75]))
    let medians = marks.cells.filter { $0.id.hasPrefix("median") }
    #expect(close(numbers(medians.map(\.y)), [8, 10]))
    // 19 lies above 11.75 + 1.5 * 4.25; the whisker of B ends at 12.
    #expect(numbers(marks.points.map(\.y)) == [19])
    #expect(Set(numbers(marks.cells.filter { $0.id.hasPrefix("cap") }.map(\.y))) == [3, 16, 6, 12])
}

@Test func distributionSteps() throws {
    let cdf = try Marks("sample-populations/histogram/empirical-cdf")
    let a = try #require(cdf.lines.first)
    for (x, y) in [(1.0, 0.5), (3, 0.75), (5, 1)] { #expect(a.points.contains(PlanPoint(x, y))) }
    // The step holds until the next value.
    #expect(a.points.contains(PlanPoint(3, 0.5)))
    let histogram = try Marks("sample-populations/histogram/sample-frequency-histogram")
    #expect(close(histogram.blocks.map(\.y2), [2, 3, 5, 1]))
    let density = try Marks("sample-populations/histogram/variable-width-density-histogram")
    #expect(close(density.blocks.map(\.y2), [0.25, 0.25, 0.25]))
}

@Test func areaEncodesTheValue() throws {
    let bubbles = try Marks("multivariate-observations/scatter/proportional-area-bubble").points
    let small = try #require(bubbles.map(\.radius).min()), large = try #require(bubbles.map(\.radius).max())
    #expect(abs(small / large - 1.0 / 3) < 1e-9)
    let rose = try Marks("keyed-measures/polar-area/radial-rose-area")
    let reach = rose.shapes.filter { $0.id.hasPrefix("row") }.map { shape in
        shape.steps.map { step in
            switch step {
            case .move(let p), .line(let p), .curve(let p, _, _): (p.x * p.x + p.y * p.y).squareRoot()
            case .close: 0
            }
        }.max() ?? 0
    }
    #expect(reach.count == 4 && close([reach[0] / reach[1], reach[2] / reach[1]], [2.0 / 3, (2.0 / 9).squareRoot()]))
}

@Test func derivedSeries() throws {
    let total = try Marks("indexed-series/line/cumulative-sum-line")
    #expect(close(numbers(total.points.map(\.y)), [5, 3, 9, 8]))
    let change = try Marks("indexed-series/bar/consecutive-period-change")
    #expect(close(change.bars.map(\.end), [2, 5, 4]))
    #expect(change.labels.map(\.text) == ["+3", "\u{2212}1"])
    let residual = try Marks("indexed-series/line/residual-over-time")
    #expect(close(numbers(residual.points.map(\.y)), [1, -1, 1, 0]))
    let stream = try Marks("indexed-series/area/centered-streamgraph")
    let first = stream.areas.flatMap { $0.samples.filter { $0.x == 0 }.flatMap { [$0.low, $0.high] } }
    #expect(abs((first.min() ?? 9) + 2.5) < 1e-9 && abs((first.max() ?? 9) - 2.5) < 1e-9)
    let strip = try Marks("sample-populations/dot/grouped-strip-with-summary")
    #expect(close(numbers(strip.cells.map(\.y)), [5, 2]))
}

@Test func differenceAreasMeetWhereTheCurvesCross() throws {
    let areas = try Marks("indexed-series/difference/difference-area").areas
    let ends = Set(areas.flatMap(\.samples).filter { abs($0.high - $0.low) < 1e-12 }.map { ($0.x * 1e6).rounded() / 1e6 })
    #expect(ends == [0.5, 1.333333])
}

@Test func vectorsStartAtTheirSample() throws {
    let arrows = try Marks("fields/vector-field/vector-field").arrows
    #expect(arrows.map(\.toX) == [.number(1), .number(1), .number(-1), .number(-1)])
    #expect(arrows.map(\.toY) == [.number(1), .number(2), .number(2), .number(1)])
}

@Test func colourScalesUseTheData() throws {
    func positions(_ parameters: JSONValue) throws -> [Double] {
        try Marks("fields/field-raster/sampled-field-raster") { $0.parameters = parameters }.blocks.compactMap {
            if case .sequential(let t) = $0.paint.role { t } else { nil }
        }
    }
    #expect(close(try positions([:]), [0, 2.0 / 7, 1.0 / 7, 1]))
    // log(4/2) / log(9/2) = 0.460845…
    #expect(abs(try positions(["colorScale": "log"])[1] - 0.46084542) < 1e-7)
    let fine = try positions(["interpolation": "barycentric"])
    #expect(fine.count > 4 && fine.allSatisfy { (0...1).contains($0) })
}

/// Only pieces of the same stack overlap, never below a piece that is too thin or see-through to hide it.
@Test func stackedPiecesReachUnderTheNextOne() throws {
    func bar(_ start: Double, _ end: Double, category: String = "A", opacity: Double = 1) -> Layer.Bar {
        Layer.Bar(id: "\(start)", category: category, start: start, end: end, paint: Paint(.categorical(0), opacity: opacity))
    }
    func overlaps(_ bars: [Layer.Bar]) -> [[Double]] { StackSeams.overlaps(bars).map { [$0.start, $0.end] } }
    #expect(overlaps([bar(0, 4), bar(4, 9), bar(9, 10)]) == [[0, 1], [0, 1], [0, 0]])
    #expect(overlaps([bar(0, -4), bar(-4, -9)]) == [[0, -1], [0, 0]])
    #expect(overlaps([bar(4, 9), bar(0, 4)]) == [[-1, 0], [0, 0]])
    #expect(overlaps([bar(0, 4), bar(4, 9, category: "B")]) == [[0, 0], [0, 0]])
    #expect(overlaps([bar(0, 4), bar(0, -4)]) == [[0, 0], [0, 0]])
    #expect(overlaps([bar(0, 100), bar(100, 101)]) == [[0, 0], [0, 0]])
    #expect(overlaps([bar(0, 4), bar(4, 9, opacity: 0.5)]) == [[0, 0], [0, 0]])
    for selector in ["stacked-absolute-column", "stacked-proportion-column", "horizontal-stacked-composition", "horizontal-stacked-proportion"] {
        let plan = try ChartPlan(.example("keyed-measures/bar/" + selector))
        let found = plan.panels.flatMap(\.layers).flatMap { layer -> [(start: Double, end: Double)] in
            guard case .bars(let bars, _) = layer else { return [] }
            return StackSeams.overlaps(bars)
        }
        #expect(found.contains { $0.end == 1 }, "\(selector)")
    }
}

private func set(_ request: inout ChartRequest, row: Int, _ field: String, _ value: JSONValue) {
    guard var rows = request.data.arrayValue, var fields = rows[row].objectValue else { return }
    fields[field] = value
    rows[row] = .object(fields)
    request.data = .array(rows)
}
private func set(_ part: inout JSONValue, _ field: String, _ value: JSONValue) {
    var fields = part.objectValue ?? [:]
    fields[field] = value
    part = .object(fields)
}

/// The clocks of Berlin change on 29 March and 25 October 2026. Those days have 23 and 25 hours.
@Test(arguments: [("Europe/Berlin", 23.0, 25.0), ("UTC", 24.0, 24.0)]) func periodsAreElapsedTime(_ zone: String, _ spring: Double, _ autumn: Double) throws {
    let marks = try Marks("indexed-series/timeline/temporal-period-column") { request in
        set(&request.context, "timeZone", .string(zone))
        for (row, day, next) in [(0, "2026-03-29", "2026-03-30"), (1, "2026-10-25", "2026-10-26")] {
            set(&request, row: row, "start", .string(day))
            set(&request, row: row, "end", .string(next))
        }
    }
    #expect(marks.blocks.count == 2)
    #expect(zip(marks.blocks, [spring, autumn]).allSatisfy { abs(($0.x2 - $0.x1) * 24 - $1) < 1e-6 }, "\(marks.blocks.map { ($0.x2 - $0.x1) * 24 })")
}

@Test func tiesKeepTheirDeclaredOrder() throws {
    func names(_ selector: String, _ change: (inout ChartRequest) -> Void) throws -> [String] {
        var request = try ChartRequest.example(selector)
        change(&request)
        guard case .category(let names) = try ChartPlan(request).panels[0].y.scale else { return [] }
        return names
    }
    for order in ["ascending", "descending"] {
        let ranked = try names("keyed-measures/bar/horizontal-ranked-bar") { request in
            for row in 0..<3 { set(&request, row: row, "value", .number(5)) }
            set(&request.parameters, "order", .string(order))
        }
        #expect(ranked == ["Research", "Design", "Delivery"])
    }
    let frame = try names("indexed-series/rank-frames/ranked-bar-sequence") { request in
        for row in 3..<6 { set(&request, row: row, "value", .number(5)) }
    }
    #expect(frame == ["Birch", "Cedar", "Pine"])
}

/// The samples 1, 2, 9 have the median 2 and the mean 4.
@Test(arguments: [("median", [5.0, 2.0]), ("mean", [13.0 / 3, 4.0])]) func summaryIsTheDeclaredOne(_ summary: String, _ expected: [Double]) throws {
    let marks = try Marks("sample-populations/dot/grouped-strip-with-summary") { set(&$0.context, "summary", .string(summary)) }
    #expect(close(numbers(marks.cells.map(\.y)), expected), "\(marks.cells.map(\.y))")
}

/// The corners are 2, 4, 3 and 9. The cell is split along the diagonal from the lower left to the upper right corner.
@Test func interpolationUsesTheTriangleOfThePoint() throws {
    let marks = try Marks("fields/field-raster/sampled-field-raster") { set(&$0.parameters, "interpolation", .string("barycentric")) }
    func value(_ x: Double, _ y: Double) -> Double? {
        guard let block = marks.blocks.first(where: { $0.x1 < x && x < $0.x2 && $0.y1 < y && y < $0.y2 }), case .sequential(let t) = block.paint.role else { return nil }
        return 2 + t * 7
    }
    // 2 + 2x + 5y below the diagonal, 2 + 6x + y above it, at the middle of a twelfth.
    let below = try #require(value(23.0 / 24, 1.0 / 24)), above = try #require(value(1.0 / 24, 23.0 / 24))
    #expect(close([below, above], [4.125, 3.0 + 5.0 / 24]))
}

@Test func arrowsScaleAndZeroVectorsAreReported() throws {
    let marks = try Marks("fields/vector-field/vector-field") { set(&$0.parameters, "vectorScale", .number(0.5)) }
    #expect(close(numbers(marks.arrows.flatMap { [$0.toX, $0.toY] }), [0.5, 0.5, 1, 1, -0.5, 1.5, 0, 1]))
    var request = try ChartRequest.example("fields/vector-field/vector-field")
    set(&request, row: 0, "u", .number(0))
    set(&request, row: 0, "v", .number(0))
    let plan = try ChartPlan(request)
    #expect(plan.diagnostics.contains { $0.kind == .invisible && $0.message.contains("1 zero vector") }, "\(plan.diagnostics)")
}

@Test func arcsNeedTwoNodes() throws {
    var request = try ChartRequest.example("graphs/network/arc-network")
    set(&request, row: 0, "target", .string("A"))
    set(&request, row: 0, "b", .number(0))
    let loop = request
    #expect(throws: ChartIssue.self) { try ChartPlan(loop) }
}

/// A map cannot show that a region is missing, unless the caller names all of them.
@Test(arguments: ["geography/choropleth/grid-choropleth", "fields/tile-map/tile-grid-map"]) func missingRegionsAreRefused(_ selector: String) throws {
    let example = try ChartRequest.example(selector)
    let names = try #require(example.data.arrayValue).compactMap { $0["region"]?.stringValue }
    func plan(_ regions: [String]) throws -> ChartPlan {
        var request = example
        set(&request.context, "regions", .array(regions.map { .string($0) }))
        return try ChartPlan(request)
    }
    #expect(try plan(names.reversed()).items == ChartPlan(example).items)
    #expect { try plan(names + ["Y", "Z"]) } throws: { ($0 as? ChartIssue)?.code == .incomplete && "\($0)".contains("'Y', 'Z'") }
    #expect { try plan(Array(names.dropFirst())) } throws: { ($0 as? ChartIssue)?.code == .reference && ($0 as? ChartIssue)?.path == "/data/0/region" }
    #expect { try plan(names + [names[0]]) } throws: { ($0 as? ChartIssue)?.code == .schema }
    #expect { try plan([]) } throws: { ($0 as? ChartIssue)?.code == .schema }
}

/// The outline points of a shape, without the control points of its arcs.
private func outline(_ shape: Layer.Shape) -> [PlanPoint] {
    shape.steps.compactMap { step in
        switch step {
        case .move(let p), .line(let p), .curve(let p, _, _): p
        case .close: nil
        }
    }
}

@Test func gaugeShowsValuesBeyondItsBounds() throws {
    let selector = "keyed-measures/gauge/bounded-value-gauge"
    var request = try ChartRequest.example(selector)
    request.data = [["name": "Tank level", "value": 500, "lower": 50, "upper": 450]]
    #expect(throws: ChartIssue.self) { try ChartPlan(request) }
    request.context = ["unit": "litres", "overflowPolicy": "mark"]
    let above = try ChartPlan(request)
    #expect(above.diagnostics.contains { $0.message.contains("above the upper bound") })
    #expect(above.items[0].value.contains("value 500") && above.items[0].value.contains("above the upper bound"))
    // The arc covers its track exactly, the text keeps the value.
    let shapes = try Marks(selector) { $0 = request }.shapes
    #expect(shapes.count == 2 && shapes[0].steps == shapes[1].steps)
    #expect(try Marks(selector) { $0 = request }.labels.contains { $0.text == "500" })
    request.data = [["name": "Tank level", "value": 20, "lower": 50, "upper": 450]]
    #expect(try Marks(selector) { $0 = request }.shapes.count == 1)
    // A range below zero starts at its lower bound.
    request.data = [["name": "Balance", "value": 0, "lower": -100, "upper": 100]]
    let half = try #require(try Marks(selector) { $0 = request }.shapes.last)
    #expect(outline(half).contains { abs($0.x) < 1e-9 && abs($0.y - 1) < 1e-9 })
}

@Test func sunburstWithOneChildKeepsTheHole() throws {
    let marks = try Marks("trees/hierarchy-layout/radial-hierarchy") {
        $0.data = [["node": "All", "parent": "-", "depth": 0, "weight": 3], ["node": "Only", "parent": "All", "depth": 1, "weight": 3]]
    }
    let radii = outline(marks.shapes[1]).map { hypot($0.x, $0.y) }
    #expect(radii.allSatisfy { abs($0 - 1) < 1e-9 || abs($0 - 0.5 / 1.5) < 1e-9 } && radii.contains { $0 < 0.5 } && radii.contains { $0 > 0.9 })
    #expect(marks.shapes[1].steps.filter { $0 == .close }.count == 2)
}

@Test func sunburstNamesStayInsideTheirSector() throws {
    // A quarter of the outer half: the box may touch the arcs and the sides but not cross them.
    let center = Geometry.polar(45, 0.75)
    let width = Geometry.room(from: 0, to: 90, inner: 0.5, outer: 1, at: center, height: 0.14)
    #expect(width > 0.3)
    for (dx, dy) in [(-1.0, -1.0), (1, -1), (-1, 1), (1, 1)] {
        let p = PlanPoint(center.x + dx * width / 2, center.y + dy * 0.07)
        #expect(p.x >= 0 && p.y >= 0 && (0.5...1).contains(hypot(p.x, p.y)))
    }
    #expect(Geometry.room(from: 90, to: 92, inner: 0.5, outer: 1, at: Geometry.polar(91, 0.75), height: 0.14) == 0)
    #expect(Geometry.room(from: 0, to: 360, inner: 0, outer: 0.5, at: PlanPoint(0, 0), height: 0.14) > 0.95)
}

/// The names of the example fit into their sectors at 480 × 270 pt, where the radius is 102.5 pt.
/// The sizes are those of Source Sans 3 at 12 pt with a line height of 17.1 pt.
@Test func sunburstShowsTheNamesOfTheExample() throws {
    let widths = ["All": 16.0, "Search": 34.3, "Library": 35.4, "Share": 29, "Text": 20.6, "Image": 31, "Books": 31, "Maps": 26.5]
    let plan = try ChartPlan(ChartRequest.example("trees/hierarchy-layout/radial-hierarchy"))
    let labels = plan.panels[0].layers.flatMap { layer -> [Layer.Label] in if case .labels(let labels) = layer { labels } else { [] } }
    #expect(labels.count == widths.count)
    for label in labels {
        let fit = try #require(label.fit), width = try #require(widths[label.text])
        #expect(fit.x * 102.5 >= width && fit.y * 102.5 >= 17.1, "\(label.text) needs \(width) pt and has \(fit.x * 102.5) × \(fit.y * 102.5) pt")
    }
}

/// The lines of a waterfall lie at the running total, also below zero and at a total. A step of zero has no bar, so its place is crossed.
@Test func waterfallLinksItsBars() throws {
    let marks = try Marks("indexed-series/waterfall/waterfall-contributions") {
        $0.data = [["step": "Opening", "start": 0, "end": 4, "kind": "total"], ["step": "Loss", "start": 4, "end": -3, "kind": "change"],
                   ["step": "Nothing", "start": -3, "end": -3, "kind": "change"], ["step": "Closing", "start": 0, "end": -3, "kind": "total"]]
    }
    #expect(marks.shapes.map(\.steps) == [
        [.move(PlanPoint(0.35, 4)), .line(PlanPoint(0.65, 4))], [.move(PlanPoint(1.35, -3)), .line(PlanPoint(2, -3))],
        [.move(PlanPoint(2, -3)), .line(PlanPoint(2.65, -3))],
    ])
    #expect(marks.shapes.allSatisfy { $0.fill == nil && !$0.stroke.dash.isEmpty })
    // The number of the step without a bar stands on the background.
    #expect(marks.labels[2].text == "0" && marks.labels[2].paint == Paint(.label))
}
