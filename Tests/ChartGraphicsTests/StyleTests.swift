// SPDX-License-Identifier: Apache-2.0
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
