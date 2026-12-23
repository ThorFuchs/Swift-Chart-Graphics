// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import DesignTokensCore
import Testing

@Test func qualifiedInventory() throws {
    let list = try ChartProfile.catalog()
    #expect(list.count == 134)
    #expect(list.filter { $0.grade == "A" }.count == 42)
    #expect(list.filter { $0.grade == "B" }.count == 92)
    #expect(list.filter(\.overlay).count == 26)
    #expect(list.filter { $0.spec == "-" }.count == 30)
    #expect(list.contains { $0.id == ColumnPlan.selector })
    #expect(list.filter { $0.id.hasSuffix("/point-interval-estimate") }.count == 2)
}

@Test func tiesUseDeclaredOrder() throws {
    let x = Column(category: "a", value: -2)
    let y = Column(category: "b", value: -2)
    let plan = try ColumnPlan(data: [x,y], unit: "m", categoryOrder: ["b","a"], order: .descending)
    #expect(plan.columns == [y,x])
    #expect(throws: ChartInputError.invalidOrder) {
        _ = try ColumnPlan(data: [x,y], unit: "m", categoryOrder: ["a","a"])
    }
    #expect(throws: ChartInputError.duplicateCategory("a")) {
        _ = try ColumnPlan(data: [x,x], unit: "m", categoryOrder: ["a","b"])
    }
    #expect(throws: ChartInputError.nonFiniteValue("bad")) {
        _ = try ColumnPlan(data: [.init(category: "bad", value: .nan)], unit: "m", categoryOrder: ["bad"])
    }
}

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
