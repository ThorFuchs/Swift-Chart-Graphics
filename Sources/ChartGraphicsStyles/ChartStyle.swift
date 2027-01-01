// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ColorKit
import DesignTokensCore

/// Colours and a font of the host, on top of a profile of Swift-Style-Engine. What is `nil` or empty stays with the profile
/// or is mixed from what is given.
public struct ChartStyle: Hashable, Sendable {
    public var background: ChartRGB?
    /// Text and values.
    public var label: ChartRGB?
    /// Axes and grid lines.
    public var stroke: ChartRGB?
    /// Marks of a single series, and the first category.
    public var accent: ChartRGB?
    /// The categories in their order.
    public var palette: [ChartRGB]
    /// The name or the ID of a family in Swift-Fonts, such as `Lora`. The host links the pack that holds it.
    /// A family that is not there leaves the font of the profile.
    public var fontFamily: String?
    /// Gradients and patterns of the categories, in the order of ``palette``, or of the profile's categories without one.
    public var fills: [ChartFill] = []
    /// The corners of bars, cells and sectors in points.
    public var radius: Double?
    /// The gap between marks that touch in points.
    public var gap: Double?
    /// How far the upper end of a plain mark moves towards white, from 0 to 1.
    public var lift: Double?
    /// The width of data lines in points.
    public var lineWidth: Double?
    /// Where the values of bars stand. `nil` writes them behind the ends where they all have room, and draws the axis with its grid
    /// where not. With a data table `nil` leaves out both, because the table says the numbers. Only a `DiagramScene` takes it.
    public var values: ValuePlacement?
    /// The lines of the value axis. `nil` draws the normal ones where no numbers say the values. Only a `DiagramScene` takes it.
    public var grid: GridDensity?

    public init(background: ChartRGB? = nil, label: ChartRGB? = nil, stroke: ChartRGB? = nil, accent: ChartRGB? = nil,
                palette: [ChartRGB] = [], fontFamily: String? = nil) {
        self.background = background
        self.label = label
        self.stroke = stroke
        self.accent = accent
        self.palette = palette
        self.fontFamily = fontFamily
    }

    /// Whether every colour stays with the profile.
    var hasNoColors: Bool { background == nil && label == nil && stroke == nil && accent == nil && palette.isEmpty }
}

/// The colours for quantities, missing values and help lines, mixed from a ``ChartStyle``.
struct OwnScales: Hashable, Sendable {
    /// Evenly spaced from the lowest to the highest value.
    let sequential: [ChartRGB]
    /// The lowest, the neutral and the highest colour.
    let diverging: [ChartRGB]
    let missing: ChartRGB
    let guide: ChartRGB
}

extension ChartTheme {
    /// This theme in the colours and the font of the host.
    ///
    /// - Text stays readable: without a text colour of its own, a new background gets black or white where the text of
    ///   the profile would be too faint.
    /// - Categories take the accent, then the palette, then what the profile has beyond that. More categories than that
    ///   are still an error; nothing repeats.
    /// - Quantities run from a quiet tone of the background to a strong tone of the accent. Values below and above a centre
    ///   take the accent and the category colour that differs most from it.
    /// - Corners, gaps, the light gradient and the width of lines stay with the profile where the style names none.
    ///   Text sizes always do, because the layout is measured with them.
    public func styled(_ style: ChartStyle) -> ChartTheme {
        var made = self
        made.fontFamily = style.fontFamily
        guard !style.hasNoColors else {
            made.take(style)
            return made
        }
        let paper = style.background ?? background
        let ink = style.label ?? Self.ink(on: paper, preferred: label)
        made.background = paper
        made.label = ink
        made.stroke = style.stroke ?? (style.background == nil && style.label == nil ? stroke : Self.mix(ink, into: paper, 0.25))

        var categories: [ChartRGB] = []
        for color in ([style.accent].compactMap { $0 } + style.palette) where !categories.contains(color) { categories.append(color) }
        if !categories.isEmpty { made.areaFill = categories[0] }
        // The colours of the profile were chosen for its background and for each other.
        for color in colors {
            let visible = paper == background ? color : Self.strong(color, 3, on: paper, towards: ink)
            if categories.allSatisfy({ Self.distance($0, visible) > 0.2 }) { categories.append(visible) }
        }
        made.colors = categories

        let accent = made.areaFill
        let low = Self.strong(accent, 4.5, on: paper, towards: ink)
        let other = categories.dropFirst().max { Self.hueDistance($0, accent) < Self.hueDistance($1, accent) } ?? ink
        made.own = OwnScales(
            sequential: [Self.mix(accent, into: paper, 0.12), Self.mix(low, into: paper, 0.56), low],
            diverging: [low, Self.mix(ink, into: paper, 0.06), Self.strong(other, 4.5, on: paper, towards: ink)],
            missing: Self.mix(ink, into: paper, 0.16),
            guide: Self.strong(Self.mix(ink, into: paper, 0.65), 4.5, on: paper, towards: ink)
        )
        made.take(style)
        return made
    }

    /// `preferred` where it can be read on `paper`, else black or white.
    private static func ink(on paper: ChartRGB, preferred: ChartRGB) -> ChartRGB {
        if contrast(preferred, paper) >= 4.5 { return preferred }
        let black = ChartRGB(red: 0, green: 0, blue: 0), white = ChartRGB(red: 1, green: 1, blue: 1)
        return contrast(black, paper) >= contrast(white, paper) ? black : white
    }

    static func mix(_ color: ChartRGB, into other: ChartRGB, _ amount: Double) -> ChartRGB {
        ChartRGB(red: other.red + (color.red - other.red) * amount, green: other.green + (color.green - other.green) * amount,
                 blue: other.blue + (color.blue - other.blue) * amount)
    }

    /// `color`, moved towards the text colour until it has the contrast on `paper`.
    private static func strong(_ color: ChartRGB, _ ratio: Double, on paper: ChartRGB, towards ink: ChartRGB) -> ChartRGB {
        let steps = (0...20).map { mix(ink, into: color, Double($0) / 20) }
        return steps.first { contrast($0, paper) >= ratio } ?? ink
    }

    private static func distance(_ a: ChartRGB, _ b: ChartRGB) -> Double {
        let (r, g, b) = (a.red - b.red, a.green - b.green, a.blue - b.blue)
        return (r * r + g * g + b * b).squareRoot()
    }

    /// How far two colours lie apart on the circle of hues, less where one of them is grey.
    private static func hueDistance(_ a: ChartRGB, _ b: ChartRGB) -> Double {
        func plane(_ c: ChartRGB) -> (Double, Double) { (c.red - (c.green + c.blue) / 2, (c.green - c.blue) * 0.866) }
        let (p, q) = (plane(a), plane(b))
        return ((p.0 - q.0) * (p.0 - q.0) + (p.1 - q.1) * (p.1 - q.1)).squareRoot()
    }

    /// The colour at `position` from 0 to 1 between evenly spaced colours, straight in OKLab as in Swift-Style-Engine.
    static func sample(_ colors: [ChartRGB], at position: Double) throws -> ChartRGB {
        guard (0...1).contains(position) else { throw ChartScaleError.positionOutOfRange }
        let last = Double(colors.count - 1), index = (position * last).rounded()
        if abs(position * last - index) < 1e-12 { return colors[Int(index)] }
        let gradient = try ColorGradient(stops: colors.enumerated().map { .init(ColorKit.Color($1), at: Double($0) / last) })
        let c = gradient.sample(at: position).color.components(in: .srgb).map { min(1, max(0, $0)) }
        return ChartRGB(red: c[0], green: c[1], blue: c[2])
    }
}
