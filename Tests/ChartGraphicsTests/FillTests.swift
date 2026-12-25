// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
@testable import ChartGraphicsStyles
import DesignTokensCore
import Testing

private func color(_ hex: UInt32) -> ChartRGB {
    ChartRGB(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
}
private let night = color(0x101040), sky = color(0x90C8FF)

private func theme(_ change: (inout ChartStyle) -> Void) throws -> ChartTheme {
    var style = ChartStyle()
    change(&style)
    return try ChartTheme(profile: .rounded, context: .standard).styled(style)
}

/// A gradient or a pattern on a colour that stands for a number would read as another value.
@Test func quantitiesStayPlain() throws {
    let made = try theme { $0.fills = Array(repeating: .pattern("dots.fine"), count: 3); $0.lift = 0.5 }
    for role in [ColorRole.sequential(0.4), .diverging(-0.4), .missing, .label, .background, .muted, .contrast(on: .area)] {
        #expect(try made.fill(role) == nil && made.gradientStart(role) == nil && !made.isPatterned(role), "\(role)")
    }
    for role in [ColorRole.area, .categorical(0), .categorical(2)] { #expect(made.isPatterned(role), "\(role)") }
    #expect(try made.fill(.categorical(3)) == nil && made.gradientStart(.categorical(3)) != nil)
}

@Test func gradientsRunFromEdgeToEdge() throws {
    let stops = [ChartFill.Stop(offset: 0, color: sky), .init(offset: 1, color: night)]
    for (angle, start, end) in [(0.0, PlanPoint(0, 0.5), PlanPoint(1, 0.5)), (90, PlanPoint(0.5, 0), PlanPoint(0.5, 1)), (45, PlanPoint(0, 0), PlanPoint(1, 1)), (180, PlanPoint(1, 0.5), PlanPoint(0, 0.5))] {
        guard case .gradient(let colors, let a, let b)? = try theme({ $0.fills = [.gradient(angle: angle, stops: stops)] }).fill(.area) else { Issue.record("no gradient"); continue }
        #expect(colors == stops && [a.x - start.x, a.y - start.y, b.x - end.x, b.y - end.y].allSatisfy { abs($0) < 1e-9 }, "\(angle)")
    }
}

/// Text on a gradient has to be read on its lightest and on its darkest colour.
@Test func textFollowsTheWorstPartOfAGradient() throws {
    let made = try theme { $0.palette = [night, sky]; $0.fills = [.gradient(stops: [.init(offset: 0, color: color(0xC8E0FF)), .init(offset: 1, color: sky)])] }
    #expect(try made.color(.contrast(on: .categorical(0))) == made.label && made.white(on: .categorical(0)) == made.label)
    let plain = try theme { $0.palette = [night, sky] }
    #expect(try plain.color(.contrast(on: .categorical(0))) == plain.background)
}

/// A dark category gives a pale pattern, and the plate of a text has the colour of its ground.
@Test func textOnAPatternIsReadOnItsGround() throws {
    let plain = try theme { $0.palette = [night] }, made = try theme { $0.palette = [night]; $0.fills = [.pattern("dots.fine")] }
    #expect(try plain.color(.contrast(on: .area)) == plain.background && made.color(.contrast(on: .area)) == made.label && made.white(on: .area) == made.label)
}

/// The accent goes first. The fills stay with the colours that they were given for.
@Test func fillsKeepTheirColours() throws {
    let made = try theme { $0.accent = color(0xC2185B); $0.palette = [night, sky]; $0.fills = [.plain, .pattern("stripes.diagonal")] }
    #expect(made.colors[2] == sky && made.isPatterned(.categorical(2)))
    #expect(!made.isPatterned(.categorical(0)) && !made.isPatterned(.categorical(1)) && !made.isPatterned(.area))
}

@Test func tilesTakeTheColourOfTheirCategory() throws {
    let made = try theme { $0.palette = [night, sky]; $0.fills = [.pattern("stripes.diagonal", background: sky, size: 10), .pattern("tessellation.hexagon")] }
    guard case .tile(let stripes)? = try made.fill(.categorical(0)), case .tile(let hexagons)? = try made.fill(.categorical(1)) else { Issue.record("no tiles"); return }
    #expect(stripes.width == 10 && stripes.height == 10 && stripes.background == sky && stripes.shapes.map(\.color) == [night])
    #expect(abs(hexagons.height / hexagons.width - 0.57735) < 1e-4)
    // An unknown key or a size that cannot be drawn leaves the colour alone.
    for fill in [ChartFill.pattern("no.such.tile"), .pattern("dots.fine", size: 0), .pattern("dots.fine", size: .nan), .gradient(stops: [])] {
        let plain = try theme { $0.palette = [night]; $0.fills = [fill] }
        #expect(try plain.fill(.area) == nil && plain.color(.area) == night)
    }
}

@Test func shapesOfTheHostReplaceThoseOfTheProfile() throws {
    let plain = try ChartTheme(profile: .rounded, context: .standard)
    let made = try theme { $0.radius = 3; $0.gap = 0; $0.lineWidth = 4 }
    #expect(made.shape.markRadius == 4 && made.shape.markGap == 0 && made.shape.markGradient == plain.shape.markGradient)
    #expect(made.strokeWidthPoints == 4 && made.fillIdentity == ["line=4.0"] && plain.fillIdentity.isEmpty)
    #expect(made.background == plain.background && made.scaleIdentity == plain.scaleIdentity)
}
