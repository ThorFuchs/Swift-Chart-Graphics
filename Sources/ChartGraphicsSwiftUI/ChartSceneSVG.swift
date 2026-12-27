// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import CoreGraphics
import CoreText

extension ChartScene {
    /// What the last drawing showed, as SVG. `size` is that of the drawing.
    package func svg(size: CGSize) throws -> String {
        try ChartSVG.check(plan, keys: options.redundancyKeys == true, fills: fills)
        guard let report = log.panels[0], let finished = log.drawn[0] else { throw ChartSVG.Unsupported(reason: "the chart was not drawn") }
        let faces = Dictionary(uniqueKeysWithValues: TextRole.allCases.map { ($0, appearance.svgFace($0)) })
        return try ChartSVG(plan: plan, finish: options.finish, title: options.title, showsNotes: options.showsNotes, keys: options.redundancyKeys == true,
                            width: Double(size.width), height: Double(size.height), finished: finished, plot: report.pageFrame, axisLabels: report.axisLabels,
                            faces: faces, measure: measure, colors: palette, starts: starts, fills: fills, marks: marks, lineWidth: appearance.theme.strokeWidthPoints).document()
    }
}

extension ChartAppearance {
    /// The face as SVG names it, with the line that SwiftUI gives its text.
    fileprivate func svgFace(_ role: TextRole) -> ChartSVG.Face {
        let face = face(role), run = runs.first { $0.role == ChartTheme.typographyPath(role) }
        let ascent = Double(CTFontGetAscent(face.font)), below = Double(CTFontGetDescent(face.font) + CTFontGetLeading(face.font))
        // The weight has a property of its own. Contextual alternates are off as in the PDF.
        let axes = (run?.face.variation ?? []).filter { $0.tag != "wght" }.map { "'\($0.tag)' \($0.value)" }.joined(separator: ", ")
        let settings = run?.face.variation.isEmpty ?? true ? "" : "font-feature-settings: 'calt' 0" + (axes.isEmpty ? "" : "; font-variation-settings: \(axes)")
        return ChartSVG.Face(family: CTFontCopyFamilyName(face.font) as String, size: Double(CTFontGetSize(face.font)), weight: run?.face.weight ?? 400, italic: run.map { $0.face.slope != .upright } ?? false,
                             tracking: face.tracking, pitch: (ascent + below).rounded(.up) + face.lineSpacing, ascent: ascent.rounded(), height: (ascent + below).rounded(.up), settings: settings)
    }
}
