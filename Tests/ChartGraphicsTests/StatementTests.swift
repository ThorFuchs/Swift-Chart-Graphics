// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
import Foundation
import Testing

private func issue(_ selector: String, _ context: [String: JSONValue] = [:], data: JSONValue? = nil) throws -> ChartIssue? {
    var request = try ChartRequest.example(selector)
    request.context = .object((request.context.objectValue ?? [:]).merging(context) { $1 })
    if let data { request.data = data }
    do { _ = try ChartPlan(request); return nil } catch { return try #require(error as? ChartIssue) }
}

/// A text about the calculation must be true of it. These are plausible texts, each wrong for the chart that is drawn.
@Test func contradictingStatementsAreRejected() throws {
    let wrong: [(String, String, String)] = [
        ("sample-populations/histogram/empirical-cdf", "weightPolicy", "weighted by population"),
        ("sample-populations/directional/directional-frequency-rose", "bearingConvention", "north clockwise radians"),
        ("keyed-measures/composition/radial-part-to-whole", "order", "value descending"),
        ("keyed-measures/unit-subset/count-proportion-unit-strip", "placement", "random jitter"),
        ("indexed-series/directional/directional-line-profile", "bearingConvention", "north clockwise radians"),
        ("indexed-series/model-diagnostic/roc-curve", "thresholdOrder", "ascending"),
        ("indexed-series/rank-frames/ranked-bar-sequence", "frameSemantics", "cumulative totals"),
        ("indexed-series/rank-frames/ranked-bar-sequence", "missingPolicy", "missing counts as zero"),
        ("indexed-series/signal-ridge/ordered-signal-ridgeline", "offsetPolicy", "each lane normalized"),
        ("fields/field-raster/categorical-field-raster", "classification", "majority filter"),
        ("fields/field-raster/sampled-field-raster", "sampling", "scattered stations"),
        ("fields/planar-path/planar-route-paths", "frame", "WGS84"),
        ("graphs/schematic-route/positioned-routes", "frame", "WGS84"),
        ("graphs/network/arc-network", "layout", "force directed"),
        ("trees/tree/cluster-dendrogram", "layout", "radial"),
    ]
    for (selector, key, text) in wrong {
        let found = try issue(selector, [key: .string(text)])
        #expect(found?.code == .unsupported && found?.path == "/context/\(key)", "\(selector): \(text)")
    }
    let tested = Set(wrong.map { "\($0.0) \($0.1)" })
    let listed = Set(Statements.supported.flatMap { selector, keys in keys.keys.map { "\(selector) \($0)" } })
    #expect(tested == listed)
}

/// The data decides whether these texts are true.
@Test func statementsAboutTheDataAreCompared() throws {
    let curve = "fields/function-curve/sampled-function-curve"
    #expect(try issue(curve, ["sampling": "regular step 0.4"])?.path == "/context/sampling")
    #expect(try issue(curve, ["sampling": "regular step x"])?.path == "/context/sampling")
    #expect(try issue(curve, ["sampling": "adaptive"]) == nil)

    let raster = "fields/field-raster/sampled-field-raster"
    let uneven = JSONValue.array([0, 1, 5].flatMap { x in [0, 1].map { y in ["x": .number(x), "y": .number(y), "value": .number(x + y + 1)] } })
    #expect(try issue(raster, data: uneven)?.path == "/context/sampling")
    #expect(try issue(raster, ["sampling": "rectilinear grid"], data: uneven) == nil)

    let profile = "indexed-series/directional/directional-line-profile"
    let gap = JSONValue.array([0, 45, 90, 270].map { ["bearing": .number($0), "magnitude": 1] })
    #expect(try issue(profile, data: gap)?.path == "/context/missingPolicy")
    #expect(try issue(profile, ["missingPolicy": "sensor offline"], data: gap) == nil)
}

@Test func stepsAreComparedAtAnyScale() {
    #expect(Statements.unevenStep([1]) == nil)
    #expect(Statements.unevenStep((0...100).map { Double($0) * 0.1 }) == nil)
    #expect(Statements.unevenStep((0...100).map { 1e6 + Double($0) * 0.1 }) == nil)
    #expect(Statements.unevenStep([0, 1e-9, 5e-9]) == 1e-9)
    #expect(Statements.unevenStep([0, 0.5, 1], step: 0.4) == 0)
}
