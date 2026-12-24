// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
import Testing

private func bar(_ category: String, _ start: Double, _ end: Double, width: Extent = .ratio(0.7), dodge: String? = nil) -> Layer.Bar {
    Layer.Bar(id: "\(category)\(start)", category: category, start: start, end: end, paint: Paint(.categorical(0)), dodge: dodge, width: width)
}
private func block(_ x1: Double, _ x2: Double, _ y1: Double, _ y2: Double) -> Layer.Block {
    Layer.Block(id: "\(x1) \(y1)", x1: x1, x2: x2, y1: y1, y2: y2, paint: Paint(.area))
}
private func flags(_ bars: [Layer.Bar]) -> [[Bool]] { MarkGaps.touching(bars).map { [$0.start, $0.end] } }

@Test func onlyInnerEndsOfAStackGetAGap() {
    #expect(flags([bar("a", 0, 1), bar("a", 1, 3), bar("a", 3, 4)]) == [[false, true], [true, true], [true, false]])
    // The order of the pieces, rounding and the direction don't matter.
    #expect(flags([bar("a", 0.1 + 0.2, 1), bar("a", 0, 0.3)]) == [[true, false], [false, true]])
    #expect(flags([bar("a", 0, -1), bar("a", -1, -3)]) == [[false, true], [true, false]])
}

@Test func otherBarsKeepBothEnds() {
    let single = [false, false]
    // Another category, the two sides of a zero line, bars beside each other, a narrow bar over a wide one, an empty piece.
    #expect(flags([bar("a", 0, 1), bar("b", 1, 2)]) == [single, single])
    #expect(flags([bar("a", 0, 1), bar("a", 0, -1)]) == [single, single])
    #expect(flags([bar("a", 0, 1, dodge: "x"), bar("a", 1, 2, dodge: "y")]) == [single, single])
    #expect(flags([bar("a", 0, 1), bar("a", 1, 2, width: .ratio(0.3))]) == [single, single])
    #expect(flags([bar("a", 0, 1), bar("a", 1, 1)]) == [single, single])
    #expect(MarkGaps.touching([Layer.Bar]()).isEmpty)
}

@Test func blocksGetGapsWhereTheyMeet() {
    // A histogram: the bins meet at their sides, the height keeps its value.
    #expect(MarkGaps.touching([block(0, 1, 0, 5), block(1, 2, 0, 3), block(3, 4, 0, 2)]) == [.init(x2: true), .init(x1: true), .init()])
    #expect(MarkGaps.touching([block(0, 1, 0, 1), block(0, 1, 1, 2)]) == [.init(y2: true), .init(y1: true)])
    // Corners alone don't meet, and reversed bounds mean the same block.
    #expect(MarkGaps.touching([block(0, 1, 0, 1), block(1, 2, 1, 2)]) == [.init(), .init()])
    #expect(MarkGaps.touching([block(1, 0, 1, 0), block(1, 2, 0, 1)]) == [.init(x2: true), .init(x1: true)])
}

@Test func smallMarksStayVisible() {
    #expect(MarkGaps.inset(1.875, length: 100) == 0.9375)
    #expect(MarkGaps.inset(1.875, length: 0.6) == 0.6 / 6)
    #expect(MarkGaps.inset(1.875, length: 0) == 0)
}
