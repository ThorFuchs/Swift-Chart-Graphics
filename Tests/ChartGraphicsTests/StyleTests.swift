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
    #expect(try ChartTheme.contrast(style.color(.muted), style.background) >= 4.5)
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

@Test func theClassicProfileIsPlain() throws {
    for context in ChartTheme.Context.allCases {
        let style = try ChartTheme(profile: .v1, context: context)
        #expect(style.shape == .plain)
        #expect(try style.gradientStart(.area) == nil && style.gradientStart(.categorical(0)) == nil)
    }
}

/// The second profile has everything that the charts need, and its gradient never touches a colour that stands for a number.
@Test(arguments: ChartTheme.Context.allCases) func theRoundedProfileDrawsEveryChart(_ context: ChartTheme.Context) throws {
    let style = try ChartTheme(profile: .rounded, context: context), classic = try ChartTheme(profile: .v1, context: context)
    // Without a choice it has its own scales, with eight categories. With the first ones a quantity has the colour of the first profile.
    #expect(try style.scaleIdentity == ChartTheme(profile: .rounded, context: context, scales: .rounded).scaleIdentity)
    #expect(try style.categorical(count: 8).count == 8)
    let earlier = try ChartTheme(profile: .rounded, context: context, scales: .v1)
    #expect(style.shape.markRadius > 0 && style.shape.markGap > 0 && style.shape.markGradient > 0)
    #expect(try style.categorical(count: 3) != classic.categorical(count: 3))
    #expect(ChartTheme.contrast(style.label, style.background) >= 4.5)
    for profile in try ChartProfile.catalog() {
        for role in try style.palette(for: ChartPlan(.example(profile.id))).keys {
            let top = try style.gradientStart(role)
            switch role {
            case .area, .categorical: #expect(top != nil)
            default: #expect(top == nil, "\(role)")
            }
            if role.isQuantitative { #expect(try earlier.color(role) == classic.color(role)) }
        }
    }
    // Letters on a fill are readable at both of its ends.
    for role in [ColorRole.area] + (0..<3).map(ColorRole.categorical) {
        let text = try style.color(.contrast(on: role)), top = try #require(try style.gradientStart(role))
        #expect(try ChartTheme.contrast(text, style.color(role)) >= 3 && ChartTheme.contrast(text, top) >= 3, "\(context) \(role)")
    }
}

/// Every token of the style binding, taken out of the theme one at a time. No colour, width or typography gets a substitute.
@Test func missingTokensAreRefused() throws {
    let map = try DiagramProfile.v1.styleBindings()
    let paths = ["background", "labelColor", "stroke", "areaFill", "strokeWidth"].compactMap { map.roleBindings[$0] }
        + map.palette.categorical + map.typographyRoles
    #expect(paths.count == 16)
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

/// The palettes and roles come from Swift-Style-Engine. A binding that this package was not tested with is an error, not a guess.
@Test func unknownScaleBindingsAreRefused() throws {
    func change(_ edit: (inout ChartScaleBinding) -> Void) throws -> ChartScaleBinding {
        var binding = try ChartScaleProfile.v1.binding()
        edit(&binding)
        return binding
    }
    #expect(throws: Never.self) { try damagedTheme(scales: change { _ in }) }
    #expect(throws: ChartScaleError.unsupportedBinding("chart-scales-v1", version: 2)) { try damagedTheme(scales: change { $0.version = 2 }) }
    #expect(throws: ChartScaleError.missingPalette("sequential.unknown")) { try damagedTheme(scales: change { $0.sequential.palette = "sequential.unknown" }) }
    #expect(throws: ChartScaleError.changedPalette("diverging.blue-orange")) { try damagedTheme(scales: change { $0.diverging.centerIndex = 2 }) }
    #expect(throws: ChartScaleError.unresolvedRole("semantic.color.unknown")) { try damagedTheme(scales: change { $0.missing = "semantic.color.unknown" }) }
    #expect(throws: ChartScaleError.unresolvedRole("semantic.color.unknown")) { try damagedTheme(scales: change { $0.guideLine = "semantic.color.unknown" }) }
    #expect(throws: ChartScaleError.unsupportedContext("theme=midnight")) { try damagedTheme(.midnight, scales: change { $0.themes = ["editorial"] }) }
}

/// Without chart scales a chart draws exactly when it needs none, and the others name the role that has no colour.
@Test(arguments: ChartTheme.Context.allCases) func chartsWithoutQuantitiesNeedNoScales(_ context: ChartTheme.Context) throws {
    let plain = try ChartTheme(profile: .v1, context: context, scales: nil), full = try ChartTheme(profile: .v1, context: context)
    #expect(throws: ChartThemeError.unsupportedStyle(role: "missing")) { try plain.color(.missing) }
    #expect(throws: ChartThemeError.unsupportedStyle(role: "sequential(0.5)")) { try plain.color(.sequential(0.5)) }
    #expect(try plain.color(.muted) == plain.label)
    var drawn: Set<String> = []
    for profile in try ChartProfile.catalog() {
        let plan = try ChartPlan(.example(profile.id))
        if plan.colorRoles.contains(where: { $0.isQuantitative || $0 == .missing }) {
            #expect(throws: ChartThemeError.self, "\(profile.id)") { try plain.palette(for: plan) }
        } else {
            let wanted = try full.palette(for: plan).filter { $0.key != .muted }
            #expect(try plain.palette(for: plan).filter { $0.key != .muted } == wanted, "\(profile.id)")
            drawn.insert(profile.id)
        }
    }
    #expect(drawn.count > 90)
    #expect(drawn.contains("keyed-measures/bar/grouped-column") && !drawn.contains("indexed-grids/heatmap-records/categorical-heatmap"))
}

/// What the pictures were reviewed with. The roles of the style binding and of the chart scales agree on lines.
@Test(arguments: ChartTheme.Context.allCases) func scalesMatchTheirRoles(_ context: ChartTheme.Context) throws {
    let style = try ChartTheme(profile: .v1, context: context), scales = try #require(style.scales)
    #expect(scales.binding.id == "chart-scales-v1" && scales.binding.version == 1)
    #expect(scales.gridLine == style.stroke && scales.referenceMark == style.label)
    #expect(try scales.categorical(count: 3) == style.categorical(count: 3))
    // Low to high, below to above, and no data is neither zero nor the lowest value.
    #expect(try style.color(.sequential(0)) == scales.sequentialMembers.first && style.color(.sequential(1)) == scales.sequentialMembers.last)
    #expect(try style.color(.diverging(-1)) == scales.divergingMembers.first && style.color(.diverging(0)) == scales.divergingMembers[3])
    let missing = try style.color(.missing)
    #expect(try missing != style.color(.sequential(0)) && missing != style.color(.diverging(0)) && missing != style.background)
    // Lines are visible on the background, and a reference mark more than the grid.
    #expect(ChartTheme.contrast(style.stroke, style.background) > 1.5)
    #expect(ChartTheme.contrast(style.label, style.background) > ChartTheme.contrast(style.stroke, style.background) * 2)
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
                                             scales: ChartScaleBinding? = nil) throws -> ChartTheme {
    let profile = DiagramProfile.v1
    let resolver = try document.map { try DTCGResolver(data: JSONSerialization.data(withJSONObject: $0)) } ?? profile.resolver()
    return try ChartTheme(profile: profile, context: context, bindings: bindings ?? profile.styleBindings(), resolver: resolver, scales: scales ?? ChartScaleProfile.v1.binding())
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
