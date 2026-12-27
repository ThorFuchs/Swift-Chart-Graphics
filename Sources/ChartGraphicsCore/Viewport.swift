// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The part of the plots that a live view shows. It is transient, like the selection: the plan, its table and an export never change.
public struct ChartViewport: Hashable, Sendable {
    public static let whole = ChartViewport()
    public static let largestScale = 32.0

    /// The visible part of the whole plot, from 0 to 1, with y downward.
    public private(set) var window = PlanRect(x: 0, y: 0, width: 1, height: 1)

    public init() {}

    public var scale: Double { 1 / window.width }
    public var isWhole: Bool { window.width >= 1 }

    /// Zooms by `factor` and keeps the place under `anchor` where it is. The anchor is a position in the visible plot, from 0 to 1.
    public func zoomed(by factor: Double, at anchor: PlanPoint = PlanPoint(0.5, 0.5)) -> ChartViewport {
        guard factor.isFinite, factor > 0, anchor.x.isFinite, anchor.y.isFinite else { return self }
        let size = 1 / min(Self.largestScale, max(1, scale * factor))
        let a = PlanPoint(min(1, max(0, anchor.x)), min(1, max(0, anchor.y)))
        return placed(x: window.x + a.x * (window.width - size), y: window.y + a.y * (window.height - size), size: size)
    }

    /// Moves the window. One is the width or height of the visible plot.
    public func moved(x: Double, y: Double) -> ChartViewport {
        guard x.isFinite, y.isFinite else { return self }
        return placed(x: window.x + x * window.width, y: window.y + y * window.height, size: window.width)
    }

    /// Moves only as far as needed to show a position of the whole plot, with a margin around it.
    public func revealing(_ p: PlanPoint) -> ChartViewport {
        let margin = window.width * 0.1
        func start(_ p: Double, _ low: Double) -> Double { min(max(low, p + margin - window.width), p - margin) }
        return placed(x: start(p.x, window.x), y: start(p.y, window.y), size: window.width)
    }

    /// The window always lies within the plot.
    private func placed(x: Double, y: Double, size: Double) -> ChartViewport {
        guard size < 1 else { return .whole }
        var out = self
        out.window = PlanRect(x: min(1 - size, max(0, x)), y: min(1 - size, max(0, y)), width: size, height: size)
        return out
    }
}

extension Panel {
    /// The same panel with its numeric axes cut to the window. Categories always stay complete.
    public func visible(_ viewport: ChartViewport, format: ChartNumberFormat) -> Panel {
        guard !viewport.isWhole else { return self }
        let w = viewport.window
        var out = self
        out.x = x.visible(from: w.x, to: w.maxX, format)
        out.y = y.visible(from: 1 - w.maxY, to: 1 - w.y, format)
        out.trailing = trailing?.visible(from: 1 - w.maxY, to: 1 - w.y, format)
        return out
    }
}

extension Axis {
    fileprivate func visible(from: Double, to: Double, _ format: ChartNumberFormat) -> Axis {
        guard case .number(let a, let b) = scale else { return self }
        var out = self
        let low = a + from * (b - a), high = a + to * (b - a), slack = (high - low) * 1e-9
        out.scale = .number(lower: low, upper: high)
        out.ticks = ticks.filter { $0.value >= low - slack && $0.value <= high + slack }
        // Finer ticks only where the labels are the plain values. Dates, names and logarithms keep the ticks they have.
        if out.ticks.count < 3, !ticks.isEmpty, isQuantitative, ticks.allSatisfy({ format.exact($0.value) == $0.label }) {
            out.ticks = Ticks.nice(low, high, format: format, extend: false).ticks
        }
        return out
    }
}

extension ChartPlan {
    /// False when every axis holds categories only.
    public var isZoomable: Bool {
        panels.contains { panel in
            [panel.x.scale, panel.y.scale].contains { if case .number = $0 { true } else { false } }
        }
    }

    /// The place of an item in its whole plot, from 0 to 1, with y downward.
    public func place(of item: ChartItem) -> PlanPoint? {
        guard panels.indices.contains(item.panel) else { return nil }
        return PlotTransform(panel: panels[item.panel], frame: PlanRect(x: 0, y: 0, width: 1, height: 1)).point(item.x, item.y)
    }
}
