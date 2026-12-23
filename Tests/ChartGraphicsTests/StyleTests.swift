// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import DesignTokensCore
import Testing

@Test func profileIsExplicitAndComplete() throws {
    for mode in ChartTheme.Context.allCases {
        let style = try ChartTheme(profile: .v1, context: mode)
        #expect(style.profile.rawValue == "diagram-v1")
        #expect(Set(style.bindings.typographyRoles).count == 8)
        let palette = try style.categorical(count: 3)
        #expect(palette == style.bindings.categoricalPalette(in: style.theme))
        #expect(throws: ChartThemeError.paletteOverflow(requested: 4, available: 3)) {
            _ = try style.categorical(count: 4)
        }
        #expect(style.strokeWidthPoints == 1.5)
    }
    #expect(DiagramProfile(rawValue: "unknown") == nil)
}

@Test(arguments: ChartTheme.Context.allCases) func quantitativeScalesAreMonotonic(_ context: ChartTheme.Context) throws {
    let style = try ChartTheme(profile: .v1, context: context)
    let white = ChartRGB(red: 1, green: 1, blue: 1)
    let ramp = try stride(from: 0.0, through: 1, by: 0.05).map { ChartTheme.contrast(white, try style.color(.sequential($0))) }
    #expect(zip(ramp, ramp.dropFirst()).allSatisfy { $0 < $1 })
    // The signed scale is neutral at zero and equally strong at both ends' halves.
    let zero = try style.color(.diverging(0))
    #expect(zero.red > 0.99 && zero.green > 0.99 && zero.blue > 0.99)
    #expect(try style.color(.diverging(-1)) != style.color(.diverging(1)))
}

@Test(arguments: ChartTheme.Context.allCases) func textOnFillsIsReadable(_ context: ChartTheme.Context) throws {
    let style = try ChartTheme(profile: .v1, context: context)
    #expect(ChartTheme.contrast(style.label, style.background) >= 4.5)
    #expect(ChartTheme.contrast(style.muted, style.background) >= 4.5)
    var fills: [ColorRole] = [.area, .missing] + (0..<3).map(ColorRole.categorical)
    fills += stride(from: 0.0, through: 1, by: 0.1).flatMap { [ColorRole.sequential($0), .diverging($0 * 2 - 1)] }
    var worst = 99.0
    for fill in fills { worst = min(worst, ChartTheme.contrast(try style.color(.contrast(on: fill)), try style.color(fill))) }
    #expect(worst >= 3, "\(context) \(worst)")
}

@Test func paletteResolvesBeforeDrawing() throws {
    let style = try ChartTheme(profile: .v1, context: .standard)
    for profile in try ChartProfile.catalog() {
        let plan = try ChartPlan(.example(profile.id))
        #expect(Set(try style.palette(for: plan).keys).isSuperset(of: plan.colorRoles))
    }
    var request = try ChartRequest.example("multivariate-observations/scatter/grouped-scatter")
    request.data = .array((0..<4).map { ["group": .string("G\($0)"), "x": .number(Double($0)), "y": 1] })
    let plan = try ChartPlan(request)
    #expect(throws: ChartThemeError.paletteOverflow(requested: 4, available: 3)) { _ = try style.palette(for: plan) }
}
