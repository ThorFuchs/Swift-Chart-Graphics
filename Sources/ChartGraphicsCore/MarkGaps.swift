// SPDX-License-Identifier: Apache-2.0

/// Where a style puts a gap between marks that touch. The outer ends of a stack stay on their values:
/// a gap is taken only from the sides that meet a neighbour, half from each.
public enum MarkGaps {
    public struct Sides: Hashable, Sendable {
        public var x1 = false, x2 = false, y1 = false, y2 = false
        public init(x1: Bool = false, x2: Bool = false, y1: Bool = false, y2: Bool = false) {
            (self.x1, self.x2, self.y1, self.y2) = (x1, x2, y1, y2)
        }
    }

    /// What one side of a mark gives to the gap. A small mark keeps at least two thirds of its length, so it never disappears.
    public static func inset(_ gap: Double, length: Double) -> Double { min(gap / 2, max(0, length) / 6) }

    /// For every bar, whether its start and its end meet another piece of the same stack.
    public static func touching(_ bars: [Layer.Bar]) -> [(start: Bool, end: Bool)] {
        let edges = Edges(bars.flatMap { [$0.start, $0.end] })
        var starts: [Side: Int] = [:], ends: [Side: Int] = [:]
        func side(_ bar: Layer.Bar, _ value: Double) -> Side { Side(category: bar.category, width: bar.width, upwards: bar.end > bar.start, edge: edges[value]) }
        for bar in bars where bar.dodge == nil && bar.start != bar.end {
            starts[side(bar, bar.start), default: 0] += 1
            ends[side(bar, bar.end), default: 0] += 1
        }
        return bars.map { bar in
            guard bar.dodge == nil, bar.start != bar.end else { return (false, false) }
            return (ends[side(bar, bar.start)] != nil, starts[side(bar, bar.end)] != nil)
        }
    }

    /// For every block, which of its sides run along the side of another block. `x1` is the smaller x, `y1` the smaller y.
    public static func touching(_ blocks: [Layer.Block]) -> [Sides] {
        let xs = Edges(blocks.flatMap { [$0.x1, $0.x2] }), ys = Edges(blocks.flatMap { [$0.y1, $0.y2] })
        let boxes = blocks.map { b in
            (x1: xs[min(b.x1, b.x2)], x2: xs[max(b.x1, b.x2)], y1: ys[min(b.y1, b.y2)], y2: ys[max(b.y1, b.y2)])
        }
        // The blocks that start and end at an edge, as intervals along it.
        var fromX: [Int: [Range<Int>]] = [:], toX = fromX, fromY = fromX, toY = fromX
        for b in boxes where b.x1 < b.x2 && b.y1 < b.y2 {
            fromX[b.x1, default: []].append(b.y1..<b.y2)
            toX[b.x2, default: []].append(b.y1..<b.y2)
            fromY[b.y1, default: []].append(b.x1..<b.x2)
            toY[b.y2, default: []].append(b.x1..<b.x2)
        }
        return boxes.map { b in
            guard b.x1 < b.x2, b.y1 < b.y2 else { return Sides() }
            func meets(_ ranges: [Range<Int>]?, _ own: Range<Int>) -> Bool { ranges?.contains { $0.overlaps(own) } ?? false }
            return Sides(x1: meets(toX[b.x1], b.y1..<b.y2), x2: meets(fromX[b.x2], b.y1..<b.y2),
                         y1: meets(toY[b.y1], b.x1..<b.x2), y2: meets(fromY[b.y2], b.x1..<b.x2))
        }
    }

    private struct Side: Hashable {
        let category: String, width: Extent, upwards: Bool, edge: Int
    }

    /// Numbers the different values in order. Values that differ only by rounding are one edge.
    private struct Edges {
        private var index: [Double: Int] = [:]

        init(_ values: [Double]) {
            let sorted = Set(values).sorted()
            let tolerance = ((sorted.last ?? 0) - (sorted.first ?? 0)) * 1e-9
            var last: Double?, number = -1
            for value in sorted {
                if last.map({ value - $0 > tolerance }) ?? true { number += 1 }
                index[value] = number
                last = value
            }
        }
        subscript(_ value: Double) -> Int { index[value] ?? -1 }
    }
}
