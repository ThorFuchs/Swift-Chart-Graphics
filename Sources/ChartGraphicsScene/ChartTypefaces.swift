// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import DesignTokensCore
import DiagramKit

/// What a layout needs to know about a font at one size, in points.
public struct ChartFontMetrics {
    public var ascent: Double, descent: Double
    /// The width of one line, without additional letter spacing.
    public var width: (String) -> Double

    public init(ascent: Double, descent: Double, width: @escaping (String) -> Double) {
        (self.ascent, self.descent, self.width) = (ascent, descent, width)
    }
}

/// The font of a text role at its size.
public struct ChartTypeface {
    public var font: SceneFont
    public var size: Double
    /// Between the baselines of two lines, and the height of one.
    public var lineHeight: Double
    /// Added after every character.
    public var tracking: Double
    public var metrics: ChartFontMetrics

    public init(font: SceneFont, size: Double, lineHeight: Double, tracking: Double = 0, metrics: ChartFontMetrics) {
        (self.font, self.size, self.lineHeight, self.tracking, self.metrics) = (font, size, lineHeight, tracking, metrics)
    }

    func width(_ line: String) -> Double { line.isEmpty ? 0 : metrics.width(line) + tracking * Double(line.count) }
    /// From the upper edge of a line to its baseline. The letters stand in the middle of the line.
    var baseline: Double { (lineHeight + metrics.ascent - metrics.descent) / 2 }
}

/// The font of every text role of a chart. The style names them and the caller measures them.
public struct ChartTypefaces {
    private var faces: [TextRole: ChartTypeface]

    public init(_ face: (TextRole) throws -> ChartTypeface) rethrows {
        faces = try Dictionary(uniqueKeysWithValues: TextRole.allCases.map { ($0, try face($0)) })
    }

    /// The fonts as the theme names them.
    ///
    /// - Parameter metrics: Measures a font at a size in points, such as with `FontStack` of Swift-Typography. Who draws the scene
    ///   has to use the same font, or text runs out of its place.
    public init(_ theme: ChartTheme, metrics: (SceneFont, _ size: Double) throws -> ChartFontMetrics) throws {
        try self.init { role in
            let path = ChartTheme.typographyPath(role)
            guard let style = theme.theme.typography(path) else { throw ChartThemeError.invalidRole(path.description) }
            // Tokens are in CSS pixels.
            let font = SceneFont(family: theme.fontFamily ?? style.fontFamily, weight: style.fontWeight)
            let isNative = theme.profile == .rounded && [.axisLabel, .legendLabel, .dayLabel].contains(role), size = isNative ? SceneLook.textSize : style.fontSize * 72 / 96
            return ChartTypeface(font: font, size: size, lineHeight: size * style.lineHeight, tracking: style.letterSpacing * 72 / 96, metrics: try metrics(font, size))
        }
    }

    public subscript(role: TextRole) -> ChartTypeface {
        guard let face = faces[role] else { preconditionFailure("init resolves every role") }
        return face
    }

    func measure(_ text: String, _ role: TextRole) -> (width: Double, height: Double) {
        let face = self[role], lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        return (lines.map { face.width(String($0)) }.max() ?? 0, face.lineHeight * Double(max(1, lines.count)))
    }
}
