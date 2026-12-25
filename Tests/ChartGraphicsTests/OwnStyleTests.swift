// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
@testable import ChartGraphicsStyles
import DesignTokensCore
import Testing

private func color(_ hex: UInt32) -> ChartRGB {
    ChartRGB(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
}
private let light = ChartStyle(background: color(0xFFF4D6), label: color(0x3B0A45), stroke: color(0xA0522D), accent: color(0xC2185B),
                               palette: [0xC2185B, 0x00796B, 0x5D4037, 0xF57C00].map(color), fontFamily: "Lora")
private let dark = ChartStyle(background: color(0x10241A), label: color(0xE0FFE0), accent: color(0xFFAB40), palette: [0xFFAB40, 0x80DEEA, 0xF48FB1].map(color))

@Test(arguments: [DiagramProfile.v1, .rounded]) func anEmptyStyleChangesNothing(_ profile: DiagramProfile) throws {
    let theme = try ChartTheme(profile: profile, context: .standard), same = theme.styled(ChartStyle())
    for chart in try ChartProfile.catalog() {
        let plan = try ChartPlan(.example(chart.id))
        guard plan.categoricalCount <= theme.colors.count else { continue }
        #expect(try same.palette(for: plan) == theme.palette(for: plan))
    }
    #expect(same.scaleIdentity == theme.scaleIdentity && same.fontFamily == nil)
}

/// No colour of the profile is left in any chart, apart from categories beyond the palette of the host.
@Test(arguments: [(ChartTheme.Context.standard, light), (.midnight, dark)]) func everyRoleTakesTheStyle(_ context: ChartTheme.Context, _ style: ChartStyle) throws {
    let plain = try ChartTheme(profile: .rounded, context: context), theme = plain.styled(style)
    #expect(theme.background == style.background && theme.label == style.label)
    #expect(try theme.categorical(count: style.palette.count) == style.palette)
    #expect(theme.areaFill == style.accent && theme.shape == plain.shape && theme.fontFamily == style.fontFamily)
    #expect(theme.scaleIdentity != plain.scaleIdentity)
    for chart in try ChartProfile.catalog() {
        let plan = try ChartPlan(.example(chart.id))
        for (role, value) in try theme.palette(for: plan) {
            if case .categorical(let slot) = role, slot >= style.palette.count { continue }
            #expect(try value != plain.color(role), "\(chart.id) \(role)")
        }
    }
}

@Test(arguments: [(ChartTheme.Context.standard, light), (.midnight, dark)]) func ownScalesCanBeRead(_ context: ChartTheme.Context, _ style: ChartStyle) throws {
    let theme = try ChartTheme(profile: .rounded, context: context).styled(style)
    func strength(_ role: ColorRole) throws -> Double { try ChartTheme.contrast(theme.color(role), theme.background) }
    let ramp = try stride(from: 0.0, through: 1, by: 0.05).map { try strength(.sequential($0)) }
    #expect(zip(ramp, ramp.dropFirst()).allSatisfy { $0 < $1 })
    #expect(try strength(.diverging(0)) < 1.3 && strength(.diverging(-1)) >= 4.5 && strength(.diverging(1)) >= 4.5)
    #expect(try theme.color(.diverging(-1)) != theme.color(.diverging(1)))
    #expect(try strength(.muted) >= 4.5 && strength(.missing) > 1.1)
    var fills: [ColorRole] = [.area, .missing] + style.palette.indices.map(ColorRole.categorical)
    fills += stride(from: 0.0, through: 1, by: 0.1).flatMap { [ColorRole.sequential($0), .diverging($0 * 2 - 1)] }
    for fill in fills { #expect(try ChartTheme.contrast(theme.color(.contrast(on: fill)), theme.color(fill)) >= 3, "\(fill)") }
    #expect(throws: ChartScaleError.positionOutOfRange) { _ = try theme.color(.sequential(1.1)) }
}

/// A style may say only a little. The rest follows, and text can be read.
@Test func partialStylesAreCompleted() throws {
    let theme = try ChartTheme(profile: .rounded, context: .standard)
    let night = theme.styled(ChartStyle(background: color(0x101014)))
    #expect(ChartTheme.contrast(night.label, night.background) >= 4.5)
    #expect(night.colors.allSatisfy { ChartTheme.contrast($0, night.background) >= 2.9 })
    let accent = theme.styled(ChartStyle(accent: color(0x7A1FA2)))
    #expect(accent.areaFill == color(0x7A1FA2) && accent.background == theme.background && accent.stroke == theme.stroke)
    // The profile adds its own colours behind the one of the host, and still refuses more than there are.
    #expect(accent.colors.count > 1 && accent.colors[0] == color(0x7A1FA2) && Set(accent.colors).count == accent.colors.count)
    #expect(throws: ChartThemeError.paletteOverflow(requested: 40, available: accent.colors.count)) { _ = try accent.categorical(count: 40) }
}
