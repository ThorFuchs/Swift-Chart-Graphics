// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import CoreGraphics
import Foundation

/// Offline material for the gallery, the tests and the evidence run.
@MainActor
public enum GallerySamples {
    /// The example of the contract in Swift-Diagram-Catalog, with its own pictures.
    public static func contractScene(_ selector: String, appearance: ChartAppearance, options: ChartOptions = .init()) throws -> ChartScene {
        let example = try ChartContract.contract(for: selector).example
        let request = ChartRequest(selector: selector, data: example.data, context: example.context, parameters: example.parameters)
        return try ChartScene(plan: ChartPlan(request), appearance: appearance, options: options, assets: ChartPictures.images(in: request))
    }

    /// Forms of a chart that a parameter chooses and that look different from its example.
    public nonisolated static let forms: [(selector: String, parameter: String, value: JSONValue)] = [
        ("keyed-measures/bar/grouped-column", "orientation", "horizontal"),
        ("indexed-series/line/numeric-line", "orientation", "vertical"),
        ("sample-populations/histogram/overlapping-frequency-histogram", "mark", "lines"),
        ("indexed-series/bar/temporal-period-column", "mirrored", true),
    ]

    /// The example of the contract in one of ``forms``.
    public nonisolated static func form(_ index: Int) throws -> ChartRequest {
        let form = forms[index], example = try ChartContract.contract(for: form.selector).example
        var parameters = example.parameters.objectValue ?? [:]
        parameters[form.parameter] = form.value
        return ChartRequest(selector: form.selector, data: example.data, context: example.context, parameters: .object(parameters))
    }

    /// The small request behind the reviewed pictures and the evidence of this package, ready to draw.
    /// They show the plain finish, because it draws everything that the plan says.
    public static func scene(_ selector: String, appearance: ChartAppearance, options: ChartOptions = .init(finish: .plain)) throws -> ChartScene {
        let plan = try ChartPlan(ChartRequest.example(selector))
        return try ChartScene(plan: plan, appearance: appearance, options: options, assets: assets(for: plan))
    }

    /// Neutral drawn placeholders under the identifiers that the example asks for.
    public static func assets(for plan: ChartPlan) -> [String: CGImage] {
        Dictionary(uniqueKeysWithValues: plan.assets.sorted().enumerated().compactMap { i, name in placeholder(i).map { (name, $0) } })
    }

    private static func placeholder(_ index: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 96, height: 96, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let gray = 0.3 + 0.15 * Double(index % 3)
        context.setFillColor(CGColor(srgbRed: gray, green: gray, blue: gray, alpha: 1))
        context.fillEllipse(in: CGRect(x: 4, y: 4, width: 88, height: 88))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        let strokes = index % 4 + 1, start = (96 - (strokes * 12 - 5)) / 2
        for i in 0..<strokes { context.fill(CGRect(x: start + i * 12, y: 30, width: 7, height: 36)) }
        return context.makeImage()
    }
}
