// SPDX-License-Identifier: Apache-2.0

/// Context texts that describe what this package itself calculates or draws. Only the listed wording is true,
/// so any other is rejected instead of being printed beside a chart that contradicts it.
/// Texts about prepared data, such as an estimator or an external layout, cannot be checked and stay the caller's statement.
enum Statements {
    static let supported: [String: [String: [String]]] = [
        "sample-populations/histogram/empirical-cdf": ["weightPolicy": ["one row one observation"]],
        "sample-populations/directional/directional-frequency-rose": ["bearingConvention": ["north clockwise degrees"]],
        "keyed-measures/composition/radial-part-to-whole": ["order": ["declared input order"]],
        "keyed-measures/unit-subset/count-proportion-unit-strip": ["placement": ["deterministic illustrative layout"]],
        "indexed-series/directional/directional-line-profile": ["bearingConvention": ["north clockwise degrees"]],
        "indexed-series/model-diagnostic/roc-curve": ["thresholdOrder": ["descending"]],
        "indexed-series/rank-frames/ranked-bar-sequence": ["frameSemantics": ["ordered snapshots"], "missingPolicy": ["complete identity set"]],
        "indexed-series/signal-ridge/ordered-signal-ridgeline": ["offsetPolicy": ["common-additive-baseline"]],
        "fields/field-raster/categorical-field-raster": ["classification": ["nearest sample"]],
        "fields/field-raster/sampled-field-raster": ["sampling": ["regular grid", "rectilinear grid"]],
        "fields/planar-path/planar-route-paths": ["frame": ["cartesian"]],
        "graphs/schematic-route/positioned-routes": ["frame": ["cartesian"]],
        "graphs/network/arc-network": ["layout": ["ordinal endpoints"]],
        "trees/tree/cluster-dendrogram": ["layout": ["aligned-leaf"]],
    ]

    static func check(_ input: Input) throws {
        for (key, allowed) in (supported[input.selector] ?? [:]).sorted(by: { $0.key < $1.key }) {
            let text = try input.text(key)
            guard allowed.contains(text.lowercased()) else {
                throw ChartIssue(.unsupported, "'\(text)' does not describe this chart; \(key) is \(allowed.map { "'\($0)'" }.joined(separator: " or "))",
                                 path: "/context/\(key)")
            }
        }
    }

    /// The first position after which the step differs from `step`, or from the first step.
    static func unevenStep(_ values: [Double], step: Double? = nil) -> Double? {
        guard values.count > 1 else { return nil }
        let expected = step ?? values[1] - values[0]
        // Relative to the step, plus what rounding can lose at this distance from zero.
        return zip(values, values.dropFirst()).first { abs($1 - $0 - expected) > abs(expected) * 1e-6 + max(abs($0), abs($1)) * 1e-15 }?.0
    }
}
