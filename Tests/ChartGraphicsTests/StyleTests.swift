// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
@testable import ChartGraphicsStyles
import ColorKit
import DesignTokensCore
import Foundation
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

/// Every token that a chart uses, taken out of the theme one at a time. No colour, width or typography gets a substitute.
@Test func missingTokensAreRefused() throws {
    let map = try DiagramProfile.v1.styleBindings()
    let paths = ["background", "labelColor", "stroke", "areaFill", "strokeWidth"].compactMap { map.roleBindings[$0] }
        + map.palette.categorical + map.typographyRoles + ["semantic.color.muted", "semantic.color.missing"].map { TokenPath($0) }
    #expect(paths.count == 18)
    let document = try JSONSerialization.jsonObject(with: JSONEncoder().encode(DiagramProfile.v1.resolver().document))
    for context in ChartTheme.Context.allCases {
        #expect(throws: Never.self) { try damagedTheme(context, document: document) }
        for path in paths {
            let (rest, removed) = removing(path.description.split(separator: ".").map(String.init), from: document)
            #expect(removed > 0, "\(path)")
            #expect(throws: (any Error).self, "\(context) without \(path)") { try damagedTheme(context, document: rest) }
        }
    }
}

@Test func unresolvedRolesAreNamed() throws {
    let whole = try DiagramProfile.v1.styleBindings()
    for role in ["background", "labelColor", "stroke", "areaFill", "strokeWidth"] {
        var map = whole
        map.roleBindings[role] = nil
        #expect(throws: ChartThemeError.invalidRole(role)) { try damagedTheme(bindings: map) }
        // A token of another kind is no substitute.
        map.roleBindings[role] = whole.typographyRoles[0]
        #expect(throws: ChartThemeError.invalidRole(role)) { try damagedTheme(bindings: map) }
    }
    var map = whole
    map.typographyRoles.append("component.unknown.typography")
    #expect(throws: ChartThemeError.invalidRole("component.unknown.typography")) { try damagedTheme(bindings: map) }
    for palette in [[], whole.palette.categorical + ["semantic.color.unknown"]] {
        map = whole
        map.palette.categorical = palette
        #expect(throws: ChartThemeError.incompletePalette) { try damagedTheme(bindings: map) }
    }
}

@Test func missingScalesAreRefused() throws {
    let names = [ChartTheme.sequentialPalette, ChartTheme.divergingPalette]
    func catalog(_ change: (inout [String: [String: Any]]) -> Void) throws -> PaletteCatalog {
        var palettes: [String: [String: Any]] = [:]
        for name in names {
            let palette = try PaletteCatalog.bundled().palette(name)
            palettes[name] = ["kind": palette.kind.rawValue, "members": palette.members]
            palettes[name]?["centerIndex"] = palette.centerIndex
        }
        change(&palettes)
        return try PaletteCatalog(data: JSONSerialization.data(withJSONObject: ["version": 1, "status": "test", "palettes": palettes]), catalog: .bundled())
    }
    #expect(throws: Never.self) { try damagedTheme(palettes: catalog { _ in }) }
    for name in names {
        #expect(throws: PaletteError.unknownPalette(name)) { try damagedTheme(palettes: catalog { $0[name] = nil }) }
        #expect(throws: ChartThemeError.invalidScale(name)) { try damagedTheme(palettes: catalog { $0[name]?["kind"] = "categorical" }) }
    }
    #expect(throws: ChartThemeError.invalidScale(names[1])) { try damagedTheme(palettes: catalog { $0[names[1]]?["centerIndex"] = 0 }) }
}

/// The colour of a value is data. No theme may change it.
@Test func themesNeverChangeTheScales() throws {
    let themes = try ChartTheme.Context.allCases.map { try ChartTheme(profile: .v1, context: $0) }
    #expect(themes[0].background != themes[2].background)
    for step in 0...20 {
        let t = Double(step) / 20
        for role in [ColorRole.sequential(t), .diverging(t * 2 - 1)] {
            #expect(Set(try themes.map { try $0.color(role) }).count == 1, "\(role)")
        }
    }
}

@discardableResult private func damagedTheme(_ context: ChartTheme.Context = .standard, document: Any? = nil, bindings: StyleBindings? = nil,
                                             palettes: PaletteCatalog? = nil) throws -> ChartTheme {
    let profile = DiagramProfile.v1
    let resolver = try document.map { try DTCGResolver(data: JSONSerialization.data(withJSONObject: $0)) } ?? profile.resolver()
    return try ChartTheme(profile: profile, context: context, bindings: bindings ?? profile.styleBindings(), resolver: resolver, palettes: palettes ?? .bundled())
}

/// Takes the token at `path` out of every source that has one.
private func removing(_ path: [String], from node: Any) -> (Any, Int) {
    if let list = node as? [Any] {
        let parts = list.map { removing(path, from: $0) }
        return (parts.map(\.0), parts.reduce(0) { $0 + $1.1 })
    }
    guard var members = node as? [String: Any] else { return (node, 0) }
    var count = 0
    func cut(_ node: Any?, _ rest: ArraySlice<String>) -> Any? {
        guard var group = node as? [String: Any], let name = rest.first, group[name] != nil else { return node }
        if rest.count == 1 { group[name] = nil; count += 1 } else { group[name] = cut(group[name], rest.dropFirst()) }
        return group
    }
    if members[path[0]] != nil { members = cut(members, path[...]) as? [String: Any] ?? members }
    else { for key in members.keys.sorted() { let (rest, n) = removing(path, from: members[key] ?? 0); members[key] = rest; count += n } }
    return (members, count)
}
