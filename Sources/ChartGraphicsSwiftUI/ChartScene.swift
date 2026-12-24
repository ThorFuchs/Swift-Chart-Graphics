// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import CoreGraphics
import CryptoKit
import Foundation
import SwiftUI

public struct ChartOptions: Hashable, Sendable, Codable {
    /// Letters or signs inside filled marks. `nil` follows "Differentiate Without Color".
    public var redundancyKeys: Bool?
    public var showsNotes: Bool
    public init(redundancyKeys: Bool? = nil, showsNotes: Bool = true) {
        self.redundancyKeys = redundancyKeys
        self.showsNotes = showsNotes
    }
}

/// What the last layout did with positions and text. Read it after rendering.
@MainActor
public final class ChartLayoutLog {
    public struct PanelReport: Sendable {
        /// The plot in the panel's own coordinates.
        public var plotFrame: PlanRect
        /// The same rectangle in the coordinates of the whole drawing.
        public var pageFrame: PlanRect
        /// Largest distance in points between Swift Charts' own positions and the shared transform.
        public var deviation: Double
        /// Direct labels left out because they had no free or large enough place.
        public var omittedLabels: [String]
        public var axisLabels: AxisLabelLayout
        /// Names beside the plot that may end in an ellipsis, because two lines do not hold them.
        public var shortenedNames: [String] = []
    }
    public internal(set) var panels: [Int: PanelReport] = [:]
    public init() {}
}

/// A plan with every colour, face and asset resolved. Drawing it cannot fail.
@MainActor
public struct ChartScene {
    public let plan: ChartPlan
    public let appearance: ChartAppearance
    public let options: ChartOptions
    public let log = ChartLayoutLog()
    let assets: [String: CGImage]
    private let colors: [ColorRole: SwiftUI.Color]

    /// Images come from the host under their identifier. Nothing is loaded from a path or the network.
    public init(plan: ChartPlan, appearance: ChartAppearance, options: ChartOptions = .init(), assets: [String: CGImage] = [:]) throws {
        if let name = plan.assets.sorted().first(where: { assets[$0] == nil }) { throw ChartThemeError.missingAsset(name) }
        self.plan = plan
        self.appearance = appearance
        self.options = options
        self.assets = assets.filter { plan.assets.contains($0.key) }
        self.colors = try appearance.theme.palette(for: plan).mapValues { SwiftUI.Color(chartRGB: $0) }
    }

    func color(_ role: ColorRole) -> SwiftUI.Color {
        guard let color = colors[role] else { preconditionFailure("init resolves every role") }
        return color
    }
    func color(_ paint: Paint) -> SwiftUI.Color {
        let base = color(paint.role)
        return paint.opacity == 1 ? base : base.opacity(paint.opacity)
    }
    var surface: ChartTheme.Surface { appearance.theme.surface }
    /// The fill of a mark. Colours that stand for a quantity stay flat, so a value keeps its colour.
    func fill(_ paint: Paint) -> AnyShapeStyle {
        let base = color(paint)
        switch paint.role {
        case .area, .categorical:
            guard surface.gradient > 0, let value = try? appearance.theme.color(paint.role) else { return AnyShapeStyle(base) }
            func lift(_ c: Double) -> Double { c + (1 - c) * surface.gradient }
            let top = SwiftUI.Color(.sRGB, red: lift(value.red), green: lift(value.green), blue: lift(value.blue), opacity: value.alpha * paint.opacity)
            return AnyShapeStyle(LinearGradient(colors: [top, base], startPoint: .top, endPoint: .bottom))
        default: return AnyShapeStyle(base)
        }
    }
    func style(_ stroke: ChartGraphicsCore.Stroke) -> StrokeStyle {
        let width = stroke.width ?? appearance.theme.strokeWidthPoints
        return StrokeStyle(lineWidth: width, lineCap: surface.isPlain || !stroke.dash.isEmpty ? .butt : .round, lineJoin: .round, dash: stroke.dash.map { CGFloat($0 * max(1, width)) })
    }

    /// Changes whenever anything that affects the drawing changes, and only then.
    public func renderKey(size: CGSize, output: String) throws -> String {
        var images: [String] = []
        for (name, image) in assets.sorted(by: { $0.key < $1.key }) {
            let bytes = image.dataProvider?.data as Data? ?? Data()
            images.append("\(name)=\(image.width)x\(image.height):\(Self.hex(bytes))")
        }
        let palette = colors.keys.compactMap { role in
            (try? appearance.theme.color(role)).map { "\(role)=\($0.red),\($0.green),\($0.blue),\($0.alpha)" }
        }.sorted()
        let faces = appearance.runs.map { "\($0.role)=\($0.face.sha256)#\($0.face.faceIndex)@\($0.sizePoints)/\($0.letterSpacingPoints)/\($0.lineHeightPoints)" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let parts: [String] = [
            // The plan carries selector, data, context, parameters and number locale.
            try plan.debugJSON(pretty: false), String(decoding: try encoder.encode(options), as: UTF8.self),
            "\(Double(size.width))x\(Double(size.height))", output, appearance.theme.profile.rawValue, appearance.theme.context.rawValue,
            ChartTheme.styleRevision, Self.rendererVersion,
        ] + palette + faces + images
        return Self.hex(Data(parts.joined(separator: "\u{1F}").utf8))
    }

    /// Increase with every intended change of the drawing.
    public static let rendererVersion = "3"

    private static func hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
