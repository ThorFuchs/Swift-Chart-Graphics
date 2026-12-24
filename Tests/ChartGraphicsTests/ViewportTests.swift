// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
import Testing

private func selectors() -> [String] { ((try? ChartProfile.catalog()) ?? []).map(\.id) }

@Test func viewportStaysWithinThePlot() {
    let whole = ChartViewport.whole
    #expect(whole.isWhole && whole.scale == 1)
    #expect(whole.moved(x: 0.4, y: -3) == whole)
    #expect(whole.zoomed(by: 0.2) == whole)
    #expect(whole.zoomed(by: .nan) == whole && whole.zoomed(by: 0) == whole && whole.moved(x: .infinity, y: 0) == whole)
    #expect(whole.zoomed(by: 1e9).scale == ChartViewport.largestScale)
    let near = whole.zoomed(by: 4, at: PlanPoint(1, 0))
    #expect(near.window == PlanRect(x: 0.75, y: 0, width: 0.25, height: 0.25))
    #expect(near.moved(x: 9, y: 9).window == PlanRect(x: 0.75, y: 0.75, width: 0.25, height: 0.25))
    #expect(near.zoomed(by: 0.25) == whole)
}

@Test func zoomKeepsThePlaceUnderTheFingers() {
    let start = ChartViewport.whole.zoomed(by: 2, at: PlanPoint(0.3, 0.6)), anchor = PlanPoint(0.4, 0.7)
    let end = start.zoomed(by: 3, at: anchor)
    #expect(abs(start.window.x + anchor.x * start.window.width - end.window.x - anchor.x * end.window.width) < 1e-12)
    #expect(abs(start.window.y + anchor.y * start.window.height - end.window.y - anchor.y * end.window.height) < 1e-12)
}

@Test func revealingMovesNoFurtherThanNeeded() {
    let view = ChartViewport.whole.zoomed(by: 4, at: PlanPoint(0, 0))
    #expect(view.revealing(PlanPoint(0.1, 0.1)) == view)
    let right = view.revealing(PlanPoint(0.5, 0.1))
    #expect(abs(right.window.x - 0.275) < 1e-12 && right.window.y == 0)
    #expect(view.revealing(PlanPoint(1, 1)).window.maxX == 1)
}

/// Every position of the zoomed panel is the enlarged and moved position of the whole panel. Categories do not move.
@Test(arguments: selectors()) func zoomIsAnEnlargement(_ selector: String) throws {
    let plan = try ChartPlan(ChartRequest.example(selector)), unit = PlanRect(x: 0, y: 0, width: 1, height: 1)
    let view = ChartViewport.whole.zoomed(by: 5, at: PlanPoint(0.8, 0.3)), w = view.window
    for item in plan.items {
        let panel = plan.panels[item.panel], part = panel.visible(view, format: .posix)
        let before = try #require(plan.place(of: item)), after = try #require(PlotTransform(panel: part, frame: unit).point(item.x, item.y))
        if case .number = panel.x.scale { #expect(abs(after.x - (before.x - w.x) / w.width) < 1e-6) } else { #expect(after.x == before.x) }
        if case .number = panel.y.scale { #expect(abs(after.y - (before.y - w.y) / w.height) < 1e-6) } else { #expect(after.y == before.y) }
    }
    for panel in plan.panels {
        let part = panel.visible(view, format: .posix)
        #expect(panel.visible(.whole, format: .posix) == panel)
        #expect(part.layers == panel.layers)
        for (whole, axis) in [(panel.x, part.x), (panel.y, part.y)] {
            guard case .number(let low, let high) = axis.scale else { #expect(whole == axis); continue }
            #expect(axis.ticks.allSatisfy { $0.value >= low - (high - low) * 1e-6 && $0.value <= high + (high - low) * 1e-6 })
        }
    }
}

@Test func zoomedAxesGetFinerTicksOnlyForPlainNumbers() throws {
    let view = ChartViewport.whole.zoomed(by: 20)
    let numbers = try ChartPlan(ChartRequest.example("multivariate-observations/scatter/xy-scatter")).panels[0].visible(view, format: .posix)
    #expect(numbers.x.ticks.count >= 3 && numbers.y.ticks.count >= 3)
    let german = try ChartPlan(ChartRequest.example("multivariate-observations/scatter/xy-scatter"), format: .german).panels[0].visible(view, format: .german)
    #expect(german.x.ticks.map(\.value) == numbers.x.ticks.map(\.value))
    #expect(!german.x.ticks.contains { $0.label.contains(".") } && !numbers.x.ticks.contains { $0.label.contains(",") })
    // A tick of a logarithm carries another number than its position.
    let logarithm = Panel(title: nil, x: Axis("", .number(lower: 0, upper: 4), ticks: (0...4).map { Tick(Double($0), "\($0)0") }), y: numbers.y, equalUnits: false, layers: [])
    #expect(logarithm.visible(view, format: .posix).x.ticks.map(\.label) == ["20"])
}

@Test func onlyCategoriesCannotBeZoomed() throws {
    #expect(try !ChartPlan(ChartRequest.example("indexed-grids/heatmap-records/categorical-heatmap")).isZoomable)
    #expect(try ChartPlan(ChartRequest.example("keyed-measures/polar-area/radial-rose-area")).isZoomable)
}
