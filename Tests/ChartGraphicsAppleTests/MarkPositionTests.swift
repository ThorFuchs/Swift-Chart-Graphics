// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import CoreGraphics
import DesignTokensCore
import Foundation
import Testing

private func selectors() -> [String] { ((try? ChartProfile.catalog()) ?? []).map(\.id) }

/// Swift Charts draws the native marks, the shared transform places everything else. The picture has to show both in
/// the same place. Each mark is drawn alone, found by its pixels and compared with the transform, to one point.
/// The gaps of a style may move an end by half of their width, nothing else may.
@MainActor @Test(arguments: selectors(), DiagramProfile.allCases) func marksMeetTheTransform(_ selector: String, _ profile: DiagramProfile) throws {
    try expectMarksAtTheTransform(ChartPlan(.example(selector)), profile)
}

/// The same for the forms that a parameter chooses.
@MainActor @Test(arguments: GallerySamples.forms.indices, DiagramProfile.allCases) func formsMeetTheTransform(_ form: Int, _ profile: DiagramProfile) throws {
    try expectMarksAtTheTransform(ChartPlan(GallerySamples.form(form)), profile)
}

@MainActor private func expectMarksAtTheTransform(_ plan: ChartPlan, _ profile: DiagramProfile) throws {
    let allowed = try 1 + GalleryStyles.appearance(.standard, profile: profile).theme.shape.markGap * 72 / 96 / 2
    for panel in plan.panels.indices {
        let probes = plan.panels[panel].layers.indices.flatMap { layer in
            MarkProbe.all(plan.panels[panel].layers[layer]).map { (layer, $0) }
        }
        guard !probes.isEmpty else { continue }
        let empty = try MarkProbe.draw(plan, panel: panel, layer: nil, content: nil, profile: profile)
        let report = try #require(empty.scene.log.panels[panel])
        let t = PlotTransform(panel: plan.panels[panel], frame: report.pageFrame)
        for (layer, probe) in probes {
            let drawn = try MarkProbe.draw(plan, panel: panel, layer: layer, content: probe.layer, profile: profile)
            let found = try #require(empty.pixels.changed(drawn.pixels), "\(probe.name) is not drawn")
            for (edge, value, wanted) in probe.expected(t, found) {
                #expect(abs(value - wanted) <= allowed, "\(probe.name) \(edge): drawn at \(value), transform says \(wanted)")
            }
        }
    }
}

/// Subgroups stand beside each other in their band, in the order of the legend, whichever way the bars run.
@MainActor @Test(arguments: ["vertical", "horizontal"], DiagramProfile.allCases) func subgroupsStandBesideEachOther(_ orientation: String, _ profile: DiagramProfile) throws {
    let example = try ChartContract.contract(for: "keyed-measures/bar/grouped-column").example
    var parameters = example.parameters.objectValue ?? [:]
    parameters["orientation"] = .string(orientation)
    let plan = try ChartPlan(ChartRequest(selector: "keyed-measures/bar/grouped-column", data: example.data, context: example.context, parameters: .object(parameters)))
    let layer = try #require(plan.panels[0].layers.firstIndex { if case .bars = $0 { true } else { false } })
    guard case .bars(let bars, let horizontal) = plan.panels[0].layers[layer] else { return }
    #expect(horizontal == (orientation == "horizontal"))
    let category = try #require(bars.first).category
    let empty = try MarkProbe.draw(plan, panel: 0, layer: nil, content: nil, profile: profile)
    var end = -Double.infinity
    for index in bars.indices where bars[index].category == category {
        let drawn = try MarkProbe.draw(plan, panel: 0, layer: layer, content: MarkProbe.only(index, of: bars, horizontal: horizontal), profile: profile)
        let found = try #require(empty.pixels.changed(drawn.pixels), "\(bars[index].id) is not drawn")
        let (from, to) = horizontal ? (found.y, found.maxY) : (found.x, found.maxX)
        #expect(from >= end, "\(bars[index].id) starts at \(from), the bar before it ends at \(end)")
        end = to
    }
}

/// One unit has the same length on both axes, in the picture as well as in the transform.
@MainActor @Test(arguments: selectors()) func equalUnitsAreEqual(_ selector: String) throws {
    let scene = try GallerySamples.scene(selector, appearance: GalleryStyles.appearance(.standard))
    for size in [CGSize(width: 480, height: 270), CGSize(width: 300, height: 220), CGSize(width: 1200, height: 800)] {
        _ = try ChartExport.image(scene, size: size)
        for (index, panel) in scene.plan.panels.enumerated() where panel.equalUnits {
            let unit = PlotTransform(panel: panel, frame: try #require(scene.log.panels[index]).plotFrame).unit
            #expect(abs(unit.x / unit.y - 1) < 0.002, "\(size) \(unit)")
        }
    }
}

/// The names of a category axis stand outside the plot, each at the middle of its band.
@MainActor @Test(arguments: selectors()) func categoryNamesMeetTheirBands(_ selector: String) throws {
    let plan = try ChartPlan(.example(selector))
    for (index, panel) in plan.panels.enumerated() {
        let drawn = try MarkProbe.draw(plan, panel: index, layer: nil, content: nil)
        let frame = try #require(drawn.scene.log.panels[index]).pageFrame
        if case .category(let names) = panel.y.scale, !panel.y.hidden {
            let band = frame.height / Double(names.count)
            for (i, name) in names.enumerated() where name.contains(where: \.isLetter) {
                let row = PlanRect(x: 0, y: frame.y + Double(i) * band, width: frame.x - 2, height: band)
                let ink = try #require(drawn.pixels.ink(in: row), "\(name) is missing")
                #expect(abs(ink.y + ink.height / 2 - row.y - band / 2) <= 3, "\(name) at \(ink), band \(row)")
                #expect(ink.maxX <= frame.x - 4 && ink.x >= 4, "\(name) at \(ink), plot \(frame)")
            }
        }
        if case .category(let names) = panel.x.scale, !panel.x.hidden, drawn.scene.log.panels[index]?.axisLabels == .horizontal {
            let band = frame.width / Double(names.count)
            for (i, name) in names.enumerated() where name.contains(where: \.isLetter) {
                let column = PlanRect(x: frame.x + Double(i) * band, y: frame.maxY + 2, width: band, height: 14)
                let ink = try #require(drawn.pixels.ink(in: column), "\(name) is missing")
                #expect(abs(ink.x + ink.width / 2 - column.x - band / 2) <= 1.5, "\(name) at \(ink), band \(column)")
            }
        }
    }
}

/// Nothing but the background may touch the edge of the page. A cut label would.
@MainActor @Test(arguments: selectors()) func nothingIsCutAtTheEdge(_ selector: String) throws {
    for size in [CGSize(width: 480, height: 270), CGSize(width: 300, height: 220)] {
        let scene = try GallerySamples.scene(selector, appearance: GalleryStyles.appearance(.standard))
        let pixels = try Pixels(ChartExport.image(scene, size: size, scale: MarkProbe.scale))
        let ink = try #require(pixels.ink(in: PlanRect(x: 0, y: 0, width: size.width, height: size.height)))
        #expect(ink.x >= 2 && ink.y >= 2 && ink.maxX <= size.width - 2 && ink.maxY <= size.height - 2, "\(size) \(ink)")
    }
}

/// A single mark in the darkest colour, and where it belongs.
@MainActor
private struct MarkProbe {
    static let scale = 2.0
    let name: String
    let layer: Layer
    let expected: (PlotTransform, PlanRect) -> [(edge: String, drawn: Double, wanted: Double)]

    /// The first and the last mark of a layer. Lines and curves have no edge that a transform could name.
    static func all(_ layer: Layer) -> [MarkProbe] {
        func ends<T>(_ items: [T], _ use: (T) -> Bool = { _ in true }) -> [Int] {
            let usable = items.indices.filter { use(items[$0]) }
            return Array(Set([usable.first, usable.last].compactMap(\.self))).sorted()
        }
        func centre(_ x: PlanValue, _ y: PlanValue) -> (PlotTransform, PlanRect) -> [(String, Double, Double)] {
            { t, r in [("x", r.x + r.width / 2, t.x(x) ?? .nan), ("y", r.y + r.height / 2, t.y(y) ?? .nan)] }
        }
        func box(_ xs: [Double], _ ys: [Double]) -> (PlotTransform, PlanRect) -> [(String, Double, Double)] {
            { t, r in
                let x = xs.compactMap { t.x(.number($0)) }, y = ys.compactMap { t.y(.number($0)) }
                return [("left", r.x, x.min() ?? .nan), ("right", r.maxX, x.max() ?? .nan), ("top", r.y, y.min() ?? .nan), ("bottom", r.maxY, y.max() ?? .nan)]
            }
        }
        switch layer {
        case .bars(let bars, let horizontal):
            return ends(bars) { $0.start != $0.end }.map { i in
                let bar = bars[i]
                var all = invisible(bars, \.paint)
                all[i].paint = ink
                return MarkProbe(name: "bar \(bar.id)", layer: .bars(all, horizontal: horizontal)) { t, r in
                    // A subgroup sits beside the middle of its band, so only its ends are known.
                    let name = bar.dodge == nil ? PlanValue.category(bar.category) : nil
                    if horizontal {
                        let x = [bar.start, bar.end].compactMap { t.x(.number($0)) }
                        return [("left", r.x, x.min() ?? .nan), ("right", r.maxX, x.max() ?? .nan)] + (name.map { [("y", r.y + r.height / 2, t.y($0) ?? .nan)] } ?? [])
                    }
                    let y = [bar.start, bar.end].compactMap { t.y(.number($0)) }
                    return [("top", r.y, y.min() ?? .nan), ("bottom", r.maxY, y.max() ?? .nan)] + (name.map { [("x", r.x + r.width / 2, t.x($0) ?? .nan)] } ?? [])
                }
            }
        case .cells(let cells):
            return ends(cells).map { i in
                var all = invisible(cells, \.paint)
                all[i].paint = ink
                return MarkProbe(name: "cell \(cells[i].id)", layer: .cells(all), expected: centre(cells[i].x, cells[i].y))
            }
        case .blocks(let blocks):
            return ends(blocks) { $0.x1 != $0.x2 && $0.y1 != $0.y2 }.map { i in
                let block = blocks[i]
                var all = invisible(blocks, \.paint)
                for j in all.indices { all[j].outlined = false }
                all[i].paint = ink
                return MarkProbe(name: "block \(block.id)", layer: .blocks(all), expected: box([block.x1, block.x2], [block.y1, block.y2]))
            }
        case .areas(let areas):
            return ends(areas) { $0.samples.count > 1 }.map { i in
                let area = areas[i]
                var all = invisible(areas, \.paint)
                all[i].paint = ink
                return MarkProbe(name: "area \(area.id)", layer: .areas(all)) { t, r in
                    // An end that tapers to a point has no visible edge.
                    let sorted = area.samples.sorted { $0.x < $1.x }
                    func blunt(_ s: Layer.Area.Sample) -> Bool { (s.high - s.low) * t.unit.y > 4 }
                    return box(area.samples.map(\.x), area.samples.flatMap { [$0.low, $0.high] })(t, r).filter {
                        ($0.0 != "left" || blunt(sorted[0])) && ($0.0 != "right" || blunt(sorted[sorted.count - 1]))
                    }
                }
            }
        case .points(let points):
            return ends(points).map { i in
                var all = invisible(points, \.paint)
                for j in all.indices { (all[j].outlined, all[j].symbol) = (false, .circle) }
                all[i].paint = ink
                return MarkProbe(name: "point \(points[i].id)", layer: .points(all), expected: centre(points[i].x, points[i].y))
            }
        case .arrows(let arrows):
            return ends(arrows) { $0.fromY == $0.toY && $0.fromX != $0.toX }.map { i in
                var all = invisible(arrows, \.paint)
                all[i].paint = ink
                return MarkProbe(name: "arrow \(arrows[i].id)", layer: .arrows(all)) { t, r in [("y", r.y + r.height / 2, t.y(arrows[i].fromY) ?? .nan)] }
            }
        default: return []
        }
    }

    private static let ink = Paint(.label), clear = Paint(.label, opacity: 0)
    private static func invisible<T>(_ items: [T], _ paint: WritableKeyPath<T, Paint>) -> [T] {
        items.map { item in
            var item = item
            item[keyPath: paint] = clear
            return item
        }
    }

    /// The layer with one visible bar, the others keep their places.
    static func only(_ index: Int, of bars: [Layer.Bar], horizontal: Bool) -> Layer {
        var all = invisible(bars, \.paint)
        all[index].paint = ink
        return .bars(all, horizontal: horizontal)
    }

    /// The plan with every mark in place but invisible, except for one layer. So the layout is that of the real chart.
    static func draw(_ plan: ChartPlan, panel: Int, layer: Int?, content: Layer?, profile: DiagramProfile = .v1) throws -> (scene: ChartScene, pixels: Pixels) {
        var panels = plan.panels
        panels[panel].layers = panels[panel].layers.indices.map { i in
            if i == layer, let content { return content }
            switch panels[panel].layers[i] {
            case .bars(let items, let horizontal): return .bars(invisible(items, \.paint), horizontal: horizontal)
            case .cells(let items): return .cells(invisible(items, \.paint))
            case .blocks(let items):
                return .blocks(invisible(items, \.paint).map { block in
                    var block = block
                    block.outlined = false
                    return block
                })
            case .lines(let items): return .lines(invisible(items, \.paint))
            case .areas(let items): return .areas(invisible(items, \.paint))
            case .points(let items):
                return .points(invisible(items, \.paint).map { point in
                    var point = point
                    point.outlined = false
                    return point
                })
            case .rules(let items): return .rules(invisible(items, \.paint))
            case .sectors(let items): return .sectors(invisible(items, \.paint))
            case .labels: return .labels([])
            case .shapes: return .shapes([])
            case .arrows: return .arrows([])
            case .images: return .images([])
            }
        }
        let one = ChartPlan(selector: plan.selector, family: plan.family, sourceFrame: plan.sourceFrame, panels: panels, panelColumns: plan.panelColumns,
                            legend: plan.legend, colorScale: plan.colorScale, notes: plan.notes, diagnostics: plan.diagnostics,
                            items: plan.items, table: plan.table, summary: plan.summary, numberFormat: plan.numberFormat)
        let scene = try ChartScene(plan: one, appearance: GalleryStyles.appearance(.standard, profile: profile), options: ChartOptions(redundancyKeys: false, finish: .plain),
                                   assets: GallerySamples.assets(for: one))
        let frame = plan.sourceFrame.pointSize
        return (scene, try Pixels(ChartExport.image(scene, size: CGSize(width: frame.width, height: frame.height), scale: scale)))
    }
}

@MainActor private extension Pixels {
    /// Bounds in points of everything inside `area` that is not the background, which the first pixel shows.
    func ink(in area: PlanRect) -> PlanRect? {
        let s = MarkProbe.scale
        let rows = max(0, Int((area.y * s).rounded(.up)))..<max(0, min(height, Int(area.maxY * s)))
        let columns = max(0, Int((area.x * s).rounded(.up)))..<max(0, min(width, Int(area.maxX * s)))
        var x0 = Int.max, x1 = -1, y0 = Int.max, y1 = -1
        bytes.withUnsafeBufferPointer { a in
            for y in rows {
                for x in columns where abs(Int(a[(y * width + x) * 4]) - Int(a[0])) > 60 {
                    (x0, x1, y0, y1) = (min(x0, x), max(x1, x), min(y0, y), max(y1, y))
                }
            }
        }
        guard x1 >= 0 else { return nil }
        return PlanRect(x: Double(x0) / s, y: Double(y0) / s, width: Double(x1 - x0 + 1) / s, height: Double(y1 - y0 + 1) / s)
    }

    /// Bounds in points of everything that differs by at least half of the full contrast.
    func changed(_ other: Pixels) -> PlanRect? {
        var x0 = Int.max, x1 = -1, y0 = Int.max, y1 = -1
        bytes.withUnsafeBufferPointer { a in
            other.bytes.withUnsafeBufferPointer { b in
                for y in 0..<height where memcmp(a.baseAddress! + y * width * 4, b.baseAddress! + y * width * 4, width * 4) != 0 {
                    for x in 0..<width where abs(Int(a[(y * width + x) * 4]) - Int(b[(y * width + x) * 4])) > 90 {
                        (x0, x1, y0, y1) = (min(x0, x), max(x1, x), min(y0, y), max(y1, y))
                    }
                }
            }
        }
        guard x1 >= 0 else { return nil }
        let s = MarkProbe.scale
        return PlanRect(x: Double(x0) / s, y: Double(y0) / s, width: Double(x1 - x0 + 1) / s, height: Double(y1 - y0 + 1) / s)
    }
}
