// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import Foundation

/// Writes a drawn panel as SVG. The caller measures the text and says where the plot lies, so this needs no system framework.
/// The places follow `ChartView` and `PanelView`; a test compares the two pictures.
package struct ChartSVG {
    package static let profiles: Set<String> = ["keyed-measures/bar/grouped-column"]

    package struct Unsupported: Error, Equatable {
        package let reason: String
        package init(reason: String) { self.reason = reason }
    }

    /// The face of a text role, in points.
    package struct Face {
        package var family: String
        package var size: Double, weight: Int, italic: Bool
        package var tracking: Double
        /// Between the baselines of two lines.
        package var pitch: Double
        /// From the upper edge of a line to its baseline, and the height of one line.
        package var ascent: Double, height: Double
        /// Settings of a variable face in CSS, or empty.
        package var settings: String

        package init(family: String, size: Double, weight: Int, italic: Bool = false, tracking: Double = 0, pitch: Double, ascent: Double, height: Double, settings: String = "") {
            (self.family, self.size, self.weight, self.italic, self.tracking) = (family, size, weight, italic, tracking)
            (self.pitch, self.ascent, self.height, self.settings) = (pitch, ascent, height, settings)
        }
    }

    package var plan: ChartPlan
    package var finish: ChartFinish
    package var title: String?
    package var showsNotes: Bool
    package var keys: Bool
    package var width: Double, height: Double
    package var finished: FinishedPanel
    /// The plot on the page.
    package var plot: PlanRect
    package var axisLabels: AxisLabelLayout
    package var faces: [TextRole: Face]
    package var measure: ChartPlan.Measure
    package var colors: [ColorRole: ChartRGB]
    /// The colours at the upper ends of filled marks, where the style has a gradient.
    package var starts: [ColorRole: ChartRGB]
    package var fills: [ColorRole: ResolvedFill]
    package var marks: MarkShape?
    package var lineWidth: Double

    package init(plan: ChartPlan, finish: ChartFinish, title: String?, showsNotes: Bool, keys: Bool, width: Double, height: Double, finished: FinishedPanel, plot: PlanRect,
                 axisLabels: AxisLabelLayout, faces: [TextRole: Face], measure: @escaping ChartPlan.Measure, colors: [ColorRole: ChartRGB], starts: [ColorRole: ChartRGB],
                 fills: [ColorRole: ResolvedFill], marks: MarkShape?, lineWidth: Double) {
        (self.plan, self.finish, self.title, self.showsNotes, self.keys) = (plan, finish, title, showsNotes, keys)
        (self.width, self.height, self.finished, self.plot, self.axisLabels) = (width, height, finished, plot, axisLabels)
        (self.faces, self.measure, self.colors, self.starts, self.fills) = (faces, measure, colors, starts, fills)
        (self.marks, self.lineWidth) = (marks, lineWidth)
    }

    /// Around the whole drawing, and between its parts.
    private static let margin = 12.0, spacing = 8.0

    // MARK: Document

    /// Refuses a chart before anything is drawn.
    package static func check(_ plan: ChartPlan, keys: Bool = false, fills: [ColorRole: ResolvedFill] = [:]) throws {
        guard profiles.contains(plan.selector) else { throw Unsupported(reason: "'\(plan.selector)' has no SVG yet") }
        guard plan.dataTable == nil else { throw Unsupported(reason: "a data table has no SVG yet") }
        guard !keys else { throw Unsupported(reason: "letters on the marks have no SVG yet") }
        guard !fills.values.contains(where: { if case .tile = $0 { true } else { false } }) else { throw Unsupported(reason: "patterns have no SVG yet") }
    }

    package func document() throws -> String {
        try Self.check(plan, keys: keys, fills: fills)
        guard axisLabels != .vertical else { throw Unsupported(reason: "upright names below the plot have no SVG yet; a wider chart writes them level") }
        var body: [String] = [], gradients: [String: String] = [:]
        let t = PlotTransform(panel: finished.panel, frame: plot)
        body.append("<rect width=\"\(Self.number(width))\" height=\"\(Self.number(height))\" \(solid(.background))/>")
        let top = heading(&body, &gradients)
        grid(t, &body)
        try layers(t, &body, &gradients)
        axes(t, top: top, &body)
        breaks(t, &body)
        values(t, &body)
        valueLines(t, &body)
        changes(t, &body)
        notes(&body)
        let size = "width=\"\(Self.number(width))pt\" height=\"\(Self.number(height))pt\" viewBox=\"0 0 \(Self.number(width)) \(Self.number(height))\""
        let definitions = gradients.isEmpty ? [] : ["<defs>"] + gradients.sorted { $0.key < $1.key }.map(\.value) + ["</defs>"]
        return (["<svg xmlns=\"http://www.w3.org/2000/svg\" \(size) role=\"img\" aria-label=\"\(Self.escaped(plan.summary))\">"] + definitions + body + ["</svg>"]).joined(separator: "\n") + "\n"
    }

    /// The title and the legend. Returns the upper edge of the panel.
    private func heading(_ body: inout [String], _ gradients: inout [String: String]) -> Double {
        var y = Self.margin
        if let title, !title.isEmpty {
            let lines = wrapped(title, .chartTitle)
            body.append(text(lines, .chartTitle, .label, x: Self.margin, top: y, anchor: .start))
            y += blockHeight(lines, .chartTitle) + Self.spacing
        }
        let entries = plan.finishedLegend(finish)
        guard !entries.isEmpty else { return y }
        var x = Self.margin
        let line = face(.legendLabel).height, row = max(14, line)
        for entry in entries {
            let own = 20 + measure(entry.label, .legendLabel).width.rounded(.up)
            if x > Self.margin, x + own > width - Self.margin { (x, y) = (Self.margin, y + row + 4) }
            let radius = marks?.corner(14, 14, tiled: true) ?? 0, box = PlanRect(x: x, y: snapped(y + (row - 14) / 2), width: 14, height: 14)
            // A swatch is flat unless the host chose a gradient.
            body.append("<path d=\"\(Self.outline(box, [radius, radius, radius, radius]))\" \(fill(entry.paint, flat: true, &gradients))/>")
            body.append(text(entry.label, .legendLabel, .label, x: x + 20, top: snapped(y + (row - line) / 2), anchor: .start))
            x += own + 14
        }
        return y + row + Self.spacing
    }

    /// The texts below the panel from top to bottom: the notes, then the entries behind the member that stands for several small ones.
    private var footers: [String] {
        let own = showsNotes && !plan.notes.isEmpty ? [wrapped(plan.notes.joined(separator: " · "), .swatchCaption)] : []
        return own + (plan.othersNote.map { [$0.text(width: width - 2 * Self.margin) { measure($0, .swatchCaption).width }] } ?? [])
    }

    private func notes(_ body: inout [String]) {
        var bottom = height - Self.margin
        for lines in footers.reversed() {
            bottom -= blockHeight(lines, .swatchCaption)
            body.append(text(lines, .swatchCaption, .muted, x: Self.margin, top: bottom, anchor: .start))
            bottom -= Self.spacing
        }
    }

    // MARK: Axes

    private func grid(_ t: PlotTransform, _ body: inout [String]) {
        let panel = finished.panel
        var d = ""
        for tick in panel.x.ticks where panel.x.grid && !panel.x.hidden {
            if let x = t.x(.number(tick.value)) { d += Self.path([PlanPoint(x, plot.y), PlanPoint(x, plot.maxY)]) }
        }
        for tick in panel.y.ticks where panel.y.grid && !panel.y.hidden {
            if let y = t.y(.number(tick.value)) { d += Self.path([PlanPoint(plot.x, y), PlanPoint(plot.maxX, y)]) }
        }
        if !d.isEmpty { body.append("<path d=\"\(d)\" fill=\"none\" \(stroke(.stroke, 0.75))/>") }
    }

    private func axes(_ t: PlotTransform, top: Double, _ body: inout [String]) {
        let panel = finished.panel, refines = finish.refinesMarks
        func color(_ axis: Axis) -> ColorRole { refines && (axis.isQuantitative || axis.isTime) ? .muted : .label }
        func title(_ axis: Axis) -> Bool { !axis.hidden && !axis.title.isEmpty }
        let titles: ColorRole = refines ? .muted : .label
        if let caption = finished.caption { body.append(text(caption, .axisLabel, titles, x: Self.margin, top: top, anchor: .start)) }
        if title(panel.y) {
            let above = finished.caption == nil ? 0 : face(.axisLabel).height + 4
            body.append(text(panel.y.title, panel.y.role, titles, x: Self.margin, top: top + above, anchor: .start))
        }
        if title(panel.x) {
            let below = footers.reduce(0) { $0 + blockHeight($1, .swatchCaption) + Self.spacing }
            // Swift Charts centres the box of the title, whose width is a whole number. The words begin at its left edge.
            let width = measure(panel.x.title, panel.x.role).width
            body.append(text(panel.x.title, panel.x.role, titles, x: plot.x + (plot.width - width.rounded(.up) + width) / 2, top: height - Self.margin - below - face(panel.x.role).height, anchor: .middle))
        }
        if !panel.x.hidden {
            let places: [(PlanValue, String)] = if case .category(let names) = panel.x.scale { names.map { (.category($0), $0) } } else { panel.x.ticks.map { (.number($0.value), $0.label) } }
            for (i, place) in places.enumerated() {
                if case .thinned(let n) = axisLabels, i % n != 0 { continue }
                guard let x = t.x(place.0) else { continue }
                body.append(text(finished.lines[place.1] ?? place.1, panel.x.role, color(panel.x), x: x, top: plot.maxY + (refines ? 7 : 4), anchor: .middle))
            }
        }
        guard !panel.y.hidden else { return }
        let role = panel.y.role, line = face(role), edge = plot.x - 6
        switch panel.y.scale {
        case .number:
            for tick in panel.y.ticks {
                if let y = t.y(.number(tick.value)) { body.append(text(tick.label, role, color(panel.y), x: edge, top: y - line.height / 2, anchor: .end)) }
            }
        case .category(let names):
            // The plot begins after the names and their gap, so this is the width that they were given.
            let limit = min((plot.maxX) * 0.35, (names.map { measure($0, role).width }.max() ?? 0) + 1), row = plot.height / Double(max(1, names.count)), pitch = measure("0", role).height
            let scale = refines ? min(1, max(0.75, row / pitch)) : 1, most = refines ? min(4, max(2, Int((row - 2) / pitch))) : 2
            for name in names {
                guard let y = t.y(.category(name)) else { continue }
                let lines = TextLines.broken(name, width: limit, most: most) { measure($0, role).width * scale }.text
                body.append(text(lines, role, color(panel.y), x: edge, top: snapped(y - blockHeight(lines, role) * scale / 2), anchor: .end, scale: scale))
            }
        }
    }

    // MARK: Marks

    private func layers(_ t: PlotTransform, _ body: inout [String], _ gradients: inout [String: String]) throws {
        for layer in finished.panel.layers {
            switch layer {
            case .bars(let bars, let horizontal):
                let groups = Double(max(1, Set(bars.compactMap(\.dodge)).count))
                for bar in bars {
                    guard let span = finished.panel.span(of: bar, in: t, horizontal: horizontal),
                          let a = horizontal ? t.x(.number(bar.start)) : t.y(.number(bar.start)), let b = horizontal ? t.x(.number(bar.end)) : t.y(.number(bar.end)) else { continue }
                    guard case .ratio(let ratio) = bar.width, bar.dodge != nil else { throw Unsupported(reason: "bars without groups have no SVG yet") }
                    let middle = (span.from + span.to) / 2, thick = (span.to - span.from) * ratio, low = min(a, b), long = abs(a - b)
                    let box = horizontal ? PlanRect(x: low, y: middle - thick / 2, width: long, height: thick) : PlanRect(x: middle - thick / 2, y: low, width: thick, height: long)
                    let band = horizontal ? t.unit.y : t.unit.x
                    let path = Self.outline(box, corners(bar, thick: band * ratio / groups, long: long, horizontal: horizontal))
                    body.append("<path id=\"\(Self.identifier("bar", [bar.category, bar.dodge ?? ""]))\" d=\"\(path)\" \(fill(bar.paint, &gradients))/>")
                }
            case .rules(let rules):
                for rule in rules {
                    guard rule.from == nil, rule.to == nil, rule.stroke.dash.isEmpty else { throw Unsupported(reason: "this rule has no SVG yet") }
                    let points: [PlanPoint] = switch rule.direction {
                    case .horizontal: t.y(rule.at).map { [PlanPoint(plot.x, $0), PlanPoint(plot.maxX, $0)] } ?? []
                    case .vertical: t.x(rule.at).map { [PlanPoint($0, plot.y), PlanPoint($0, plot.maxY)] } ?? []
                    }
                    body.append("<path d=\"\(Self.path(points))\" fill=\"none\" \(stroke(rule.paint.role, rule.stroke.width ?? lineWidth, opacity: rule.paint.opacity))/>")
                }
            default: throw Unsupported(reason: "a layer of this chart has no SVG yet")
            }
        }
    }

    /// Upper left, upper right, lower right, lower left, as in `MarkLayer`.
    private func corners(_ bar: Layer.Bar, thick: Double, long: Double, horizontal: Bool) -> [Double] {
        // Swift Charts rounds the bars of a plain style by itself.
        guard let marks else { let own = min(2, thick / 2, long / 2); return [own, own, own, own] }
        let radius = horizontal ? marks.corner(long, thick) : marks.corner(thick, long)
        guard finish.refinesMarks else { return [radius, radius, radius, radius] }
        let start = bar.start == 0 || bar.standsOnStart == true ? 0 : radius, forward = bar.end >= bar.start
        let (low, high) = forward ? (start, radius) : (radius, start)
        return horizontal ? [low, high, high, low] : [high, high, low, low]
    }

    private func breaks(_ t: PlotTransform, _ body: inout [String]) {
        for sign in BreakLayout.signs(finished.panel, in: t) {
            body.append("<path d=\"\(Self.path(sign.band, closed: true))\" \(solid(.background))/>")
            body.append("<path d=\"\(sign.edges.map { Self.path([$0.a, $0.b]) }.joined())\" fill=\"none\" \(stroke(.label, 1.25)) stroke-linecap=\"round\"/>")
        }
    }

    private func values(_ t: PlotTransform, _ body: inout [String]) {
        for end in finished.values {
            guard let p = t.point(end.x, end.y) else { continue }
            let size = measure(end.text, .axisLabel), w = size.width / 2 + ChartPlan.endGap, h = size.height / 2 + ChartPlan.endGap / 2, radius = finished.markRadius
            let horizontal = end.side == .leading || end.side == .trailing, shift = end.shift * (horizontal ? t.unit.y : t.unit.x)
            let x = p.x + (end.side == .trailing ? w + radius : end.side == .leading ? -w - radius : shift)
            let y = p.y + (end.side == .below ? h + radius : end.side == .above ? -h - radius : horizontal ? shift : 0)
            body.append(centred(end.text, .axisLabel, end.role, x, y))
        }
    }

    // MARK: Annotations

    private func valueLines(_ t: PlotTransform, _ body: inout [String]) {
        let drawings = ValueLineLayout.drawings(finished, in: t, measure: measure)
        for drawing in drawings {
            let dash = ValueLineLayout.dash.map(Self.number).joined(separator: " ")
            body.append("<path d=\"\(drawing.pieces.map { Self.path([$0.a, $0.b]) }.joined())\" fill=\"none\" \(stroke(.label, ValueLineLayout.width)) stroke-dasharray=\"\(dash)\"/>")
        }
        for drawing in drawings {
            let label = drawing.label, box = PlanRect(x: label.x - 2, y: label.y, width: label.width + 4, height: label.height)
            body.append("<path d=\"\(Self.outline(box, [3, 3, 3, 3]))\" \(solid(.background))/>")
            body.append(centred(drawing.line.text, .axisLabel, .label, label.x + label.width / 2, label.y + label.height / 2))
        }
    }

    private func changes(_ t: PlotTransform, _ body: inout [String]) {
        let drawings = ChangeLayout.drawings(finished, in: t, measure: measure)
        guard !drawings.isEmpty else { return }
        var seen: [String: Int] = [:]
        let names = drawings.map { drawing -> String in
            func keys(_ end: Change.End) -> [String] {
                let place = switch end.place { case .category(let name): name; case .number(let value): plan.numberFormat.exact(value) }
                return [place, end.part ?? ""]
            }
            // Two arrows can join the same marks, one with a percentage and one with a difference.
            let name = Self.identifier("change", keys(drawing.change.from) + keys(drawing.change.to))
            seen[name, default: 0] += 1
            return seen[name] == 1 ? name : "\(name)-\(seen[name] ?? 1)"
        }
        for (drawing, name) in zip(drawings, names) {
            let line = Self.path(drawing.line), head = Self.path(drawing.head, closed: true)
            body.append("<g id=\"\(name)\">")
            if drawing.change.position == .middle {
                body.append("<path d=\"\(line)\" fill=\"none\" \(stroke(.background, ChangeLayout.width + 3)) stroke-linejoin=\"round\"/>")
                body.append("<path d=\"\(head)\" fill=\"none\" \(stroke(.background, 3)) stroke-linejoin=\"round\"/>")
            }
            if !drawing.guides.isEmpty { body.append("<path d=\"\(drawing.guides.map { Self.path([$0.a, $0.b]) }.joined())\" fill=\"none\" \(stroke(.label, ChangeLayout.width / 2))/>") }
            body.append("<path d=\"\(line)\" fill=\"none\" \(stroke(.label, ChangeLayout.width)) stroke-linejoin=\"round\"/>")
            body.append("<path d=\"\(head)\" \(solid(.label))/>")
            body.append("</g>")
        }
        // No line runs over a number, so the badges come after all arrows.
        for (drawing, name) in zip(drawings, names) {
            let badge = drawing.badge, radius = min(badge.width, badge.height) / 2
            body.append("<g id=\"\(name)-label\">")
            body.append("<path d=\"\(Self.outline(badge, [radius, radius, radius, radius]))\" \(solid(.background)) \(stroke(.label, 1))/>")
            body.append(centred(drawing.change.text, .axisLabel, .label, badge.x + badge.width / 2, badge.y + badge.height / 2))
            body.append("</g>")
        }
    }

    // MARK: Text

    private enum Anchor: String { case start, middle, end }

    private func face(_ role: TextRole) -> Face {
        guard let face = faces[role] else { preconditionFailure("the caller resolves every role") }
        return face
    }

    /// SwiftUI puts a view on whole points of the page.
    private func snapped(_ value: Double) -> Double { value.rounded() }

    private func blockHeight(_ text: String, _ role: TextRole) -> Double {
        face(role).height + face(role).pitch * Double(text.count { $0 == "\n" })
    }

    /// Lines as SwiftUI breaks them.
    private func wrapped(_ text: String, _ role: TextRole) -> String {
        TextLines.broken(text, width: width - 2 * Self.margin, most: .max) { measure($0, role).width }.text
    }

    /// A view of its own around a point. SwiftUI rounds its size up and its upper left corner to a whole point.
    private func centred(_ string: String, _ role: TextRole, _ color: ColorRole, _ x: Double, _ y: Double) -> String {
        let width = measure(string, role).width
        return text(string, role, color, x: snapped(x - width.rounded(.up) / 2) + width / 2, top: snapped(y - face(role).height / 2), anchor: .middle)
    }

    private func text(_ string: String, _ role: TextRole, _ color: ColorRole, x: Double, top: Double, anchor: Anchor, scale: Double = 1) -> String {
        let face = face(role)
        var attributes = "font-family=\"\(Self.escaped(Self.quoted(face.family))), sans-serif\" font-size=\"\(Self.number(face.size * scale))\" font-weight=\"\(face.weight)\""
        if face.italic { attributes += " font-style=\"italic\"" }
        if face.tracking != 0 { attributes += " letter-spacing=\"\(Self.number(face.tracking))\"" }
        if !face.settings.isEmpty { attributes += " style=\"\(Self.escaped(face.settings))\"" }
        attributes += " text-anchor=\"\(anchor.rawValue)\" xml:space=\"preserve\" \(solid(color))"
        return string.split(separator: "\n", omittingEmptySubsequences: false).enumerated().map { i, line in
            "<text x=\"\(Self.number(x))\" y=\"\(Self.number(top + (face.ascent + Double(i) * face.pitch) * scale))\" \(attributes)>\(Self.escaped(String(line)))</text>"
        }.joined(separator: "\n")
    }

    // MARK: Colour

    private func hex(_ role: ColorRole) -> String { Self.hex(colors[role] ?? ChartRGB(red: 0, green: 0, blue: 0)) }

    static func hex(_ color: ChartRGB) -> String {
        "#" + [color.red, color.green, color.blue].map { channel in
            let value = String(Int((min(1, max(0, channel)) * 255).rounded()), radix: 16)
            return value.count == 1 ? "0" + value : value
        }.joined()
    }

    private func solid(_ role: ColorRole, opacity: Double = 1) -> String {
        let alpha = opacity * (colors[role]?.alpha ?? 1)
        return "fill=\"\(hex(role))\"" + (alpha < 1 ? " fill-opacity=\"\(Self.number(alpha))\"" : "")
    }

    private func stroke(_ role: ColorRole, _ width: Double, opacity: Double = 1) -> String {
        let alpha = opacity * (colors[role]?.alpha ?? 1)
        return "stroke=\"\(hex(role))\" stroke-width=\"\(Self.number(width))\"" + (alpha < 1 ? " stroke-opacity=\"\(Self.number(alpha))\"" : "")
    }

    /// The fill of a mark. The name of a gradient holds its colours, so charts on one page cannot mix theirs up.
    private func fill(_ paint: Paint, flat: Bool = false, _ gradients: inout [String: String]) -> String {
        let opacity = paint.opacity < 1 ? " fill-opacity=\"\(Self.number(paint.opacity))\"" : ""
        var stops: [ChartFill.Stop] = [], start = PlanPoint(0, 0), end = PlanPoint(0, 1)
        if case .gradient(let own, let a, let b)? = fills[paint.role] {
            (stops, start, end) = (own, a, b)
        } else if !flat, let top = starts[paint.role], let color = colors[paint.role] {
            stops = [.init(offset: 0, color: top), .init(offset: 1, color: color)]
        }
        guard !stops.isEmpty else { return solid(paint.role, opacity: paint.opacity) }
        let line = [start.x, start.y, end.x, end.y].map(Self.number)
        func written(_ stop: ChartFill.Stop) -> [String] { [Self.number(stop.offset), String(Self.hex(stop.color).dropFirst()), Self.number(stop.color.alpha)] }
        let name = Self.identifier("gradient", line + stops.flatMap(written))
        gradients[name] = "<linearGradient id=\"\(name)\" x1=\"\(line[0])\" y1=\"\(line[1])\" x2=\"\(line[2])\" y2=\"\(line[3])\">" + Self.perceptual(stops).map { stop in
            "<stop offset=\"\(Self.number(stop.offset))\" stop-color=\"\(Self.hex(stop.color))\"" + (stop.color.alpha < 1 ? " stop-opacity=\"\(Self.number(stop.color.alpha))\"" : "") + "/>"
        }.joined() + "</linearGradient>"
        return "fill=\"url(#\(name))\"" + opacity
    }

    /// SwiftUI mixes the colours of a gradient evenly for the eye, SVG evenly in sRGB. Steps in between bring both together.
    private static func perceptual(_ stops: [ChartFill.Stop]) -> [ChartFill.Stop] {
        zip(stops, stops.dropFirst()).flatMap { a, b -> [ChartFill.Stop] in
            guard a.color != b.color, a.offset < b.offset else { return [a] }
            return (0..<8).map { i in
                let share = Double(i) / 8, mixed = i == 0 ? a.color : (try? ChartTheme.sample([a.color, b.color], at: share)) ?? a.color
                return .init(offset: a.offset + (b.offset - a.offset) * share,
                             color: ChartRGB(red: mixed.red, green: mixed.green, blue: mixed.blue, alpha: a.color.alpha + (b.color.alpha - a.color.alpha) * share))
            }
        } + stops.suffix(1)
    }

    // MARK: Writing

    /// Different keys never give the same identifier, because the separator cannot occur in a key.
    static func identifier(_ kind: String, _ keys: [String]) -> String {
        ([kind] + keys.map { key in
            key.utf8.map { byte in
                switch byte {
                case 48...57, 65...90, 97...122: return String(UnicodeScalar(byte))
                default: return "_" + (byte < 16 ? "0" : "") + String(byte, radix: 16, uppercase: true)
                }
            }.joined()
        }).joined(separator: "-")
    }

    /// A family name as a CSS string.
    private static func quoted(_ family: String) -> String {
        "'" + family.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'") + "'"
    }

    /// XML has no form for most control characters, so they are left out.
    static func escaped(_ text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "\t", "\n", "\r": out += "&#\(scalar.value);"
            case _ where scalar.value < 32 || scalar.value == 0xFFFE || scalar.value == 0xFFFF: continue
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    /// Thousandths of a point, without trailing zeros.
    static func number(_ value: Double) -> String {
        let scaled = (value * 1000).rounded()
        guard scaled.isFinite, abs(scaled) < 1e15 else { return "0" }
        let whole = Int(abs(scaled)), rest = whole % 1000
        var digits = String(rest)
        digits = String(repeating: "0", count: 3 - digits.count) + digits
        while digits.last == "0" { digits.removeLast() }
        return (scaled < 0 ? "-" : "") + String(whole / 1000) + (digits.isEmpty ? "" : "." + digits)
    }

    static func path(_ points: [PlanPoint], closed: Bool = false) -> String {
        points.enumerated().map { "\($0 == 0 ? "M" : "L")\(number($1.x)) \(number($1.y))" }.joined() + (closed ? "Z" : "")
    }

    /// A rectangle with the corners of Swift Charts, which begin to bend earlier than a circle. `radii` run clockwise from the upper left.
    static func outline(_ r: PlanRect, _ radii: [Double]) -> String {
        guard radii.contains(where: { $0 > 0 }) else { return path([PlanPoint(r.x, r.y), PlanPoint(r.maxX, r.y), PlanPoint(r.maxX, r.maxY), PlanPoint(r.x, r.maxY)], closed: true) }
        // Where the long bend has no room, the corner is a quarter of a circle.
        let reach = 1.528665, sides = [(0, 1, r.width), (1, 2, r.height), (2, 3, r.width), (3, 0, r.height)]
        let smooth = sides.allSatisfy { (radii[$0.0] + radii[$0.1]) * reach <= $0.2 + 1e-9 }
        // The corner, the way back along the edge before it and the way on along the edge after it.
        let corners = [(PlanPoint(r.x, r.y), PlanPoint(0, 1), PlanPoint(1, 0)), (PlanPoint(r.maxX, r.y), PlanPoint(-1, 0), PlanPoint(0, 1)),
                       (PlanPoint(r.maxX, r.maxY), PlanPoint(0, -1), PlanPoint(-1, 0)), (PlanPoint(r.x, r.maxY), PlanPoint(1, 0), PlanPoint(0, -1))]
        var d = ""
        for (i, (corner, back, on)) in corners.enumerated() {
            func at(_ a: Double, _ b: Double) -> String {
                "\(number(corner.x + (back.x * a + on.x * b) * radii[i])) \(number(corner.y + (back.y * a + on.y * b) * radii[i]))"
            }
            let start = radii[i] == 0 ? 0 : smooth ? reach : 1
            d += (i == 0 ? "M" : "L") + at(start, 0)
            guard radii[i] > 0 else { continue }
            if smooth {
                d += "C\(at(1.088493, 0)) \(at(0.868407, 0)) \(at(0.631494, 0.074911))"
                d += "C\(at(0.372824, 0.16906)) \(at(0.16906, 0.372824)) \(at(0.074911, 0.631494))"
                d += "C\(at(0, 0.868407)) \(at(0, 1.088493)) \(at(0, reach))"
            } else {
                d += "C\(at(0.447715, 0)) \(at(0, 0.447715)) \(at(0, 1))"
            }
        }
        return d + "Z"
    }
}
