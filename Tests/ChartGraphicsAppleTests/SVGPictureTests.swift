// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsStyles
@testable import ChartGraphicsSwiftUI
import CoreGraphics
import CoreText
import Foundation
import Testing

private func request(_ values: [[Double]] = [[100, 60], [125, 80]], categories: [String] = ["2024", "2025"], segments: [String] = ["Direct", "Partner"], annotations: JSONValue? = [change()],
                     parameters: JSONValue = [:], valueBreak: JSONValue? = nil, others: JSONValue? = nil) -> ChartRequest {
    let data = zip(categories, values).flatMap { name, own in zip(segments, own).map { ["category": .string(name), "segment": .string($0), "value": .number($1)] as JSONValue } }
    return ChartRequest(selector: "keyed-measures/bar/grouped-column", data: .array(data),
                        context: ["unit": "million euros", "categoryOrder": .array(categories.map { .string($0) }), "segmentOrder": .array(segments.map { .string($0) })],
                        parameters: parameters, annotations: annotations, valueBreak: valueBreak, others: others)
}
private func change(_ from: (String, String) = ("2024", "Direct"), _ to: (String, String) = ("2025", "Direct"), show: String = "percent", form: String = "angled", position: String = "above") -> JSONValue {
    ["kind": "change", "from": ["category": .string(from.0), "segment": .string(from.1)], "to": ["category": .string(to.0), "segment": .string(to.1)],
     "show": .string(show), "form": .string(form), "position": .string(position)]
}

/// "Other" with this many entries in its note.
private func other(_ count: Int, _ parameters: JSONValue = [:]) -> ChartRequest {
    let entries = (1...count).map { ["name": .string("Channel \($0)"), "value": .number(Double(140 / count))] as JSONValue }
    return request(segments: ["Direct", "Other"], parameters: parameters, others: ["role": "segment", "label": "Other", "note": true, "entries": .array(entries)])
}

private func requests() -> KeyValuePairs<String, ChartRequest> {
    let long = ["Mecklenburg-Vorpommern", "Baden-Württemberg", "Nordrhein-Westfalen"], three = [[40.0, 30, 20], [52, 28, 31], [70, 33, 40]]
    return [
        "change": request(), "change-130": request([[100, 60], [130, 80]]), "none": request(annotations: nil),
        "several": request(annotations: [change(show: "absolute"), change(show: "both"), change(("2024", "Partner"), ("2025", "Partner"), form: "straight")]),
        "middle": request(annotations: [change(position: "middle")]), "straight": request(annotations: [change(form: "straight")]),
        "horizontal": request(parameters: ["orientation": "horizontal"]), "negative": request([[100, -60], [-125, 80]], annotations: nil),
        "lines": request(annotations: [["kind": "valueLine", "at": "mean"], ["kind": "valueLine", "at": 140, "label": "Target"]]),
        "break": request([[40, 30], [2400, 28]], valueBreak: "auto"),
        "other": other(3), "other-many": other(40), "other-horizontal": other(12, ["orientation": "horizontal"]),
        "long-names": request(three, categories: long, segments: ["Direct", "Partner", "Online"], annotations: nil),
        "long-names-horizontal": request(three, categories: long, segments: ["Direct", "Partner", "Online"], annotations: nil, parameters: ["orientation": "horizontal"]),
    ]
}

/// The SVG shows what the PDF shows, in both looks, both finishes and on light and dark paper.
/// Set `CHART_DIFFS` to a folder to receive both files.
@MainActor @Test func svgShowsThePDF() throws {
    let size = CGSize(width: 480, height: 300)
    for (name, request) in requests() {
        let plan = try ChartPlan(request)
        for profile in [ChartTheme.Context.standard, .midnight].flatMap({ context in [("plain", context), ("rounded", context)] }) {
            let appearance = try GalleryStyles.appearance(profile.1, profile: profile.0 == "plain" ? .v1 : .rounded)
            for finish in [ChartFinish.refined, .plain] {
                let scene = try ChartScene(plan: plan, appearance: appearance, options: ChartOptions(title: name == "change" ? "Sales by channel" : nil, finish: finish))
                let data = try ChartExport.pdf(scene, size: size), look = "\(name) \(profile.0) \(profile.1) \(finish == .plain ? "plain" : "refined")"
                if scene.log.panels[0]?.axisLabels == .vertical {
                    // The only refusal in this list. Long names stand upright in the plain finish.
                    #expect(name == "long-names", "\(look)")
                    #expect(throws: ChartExportError.self) { try ChartExport.svg(scene, size: size) }
                    continue
                }
                let svg = try ChartExport.svg(scene, size: size), drawing = SVGDrawing(svg, appearance: appearance)
                let page = try PDFPicture.page(data, size: size), picture = try Pixels(drawing.image(size))
                #expect(drawing.problems.isEmpty, "\(look): \(drawing.problems)")
                // Two renderers place the steps of a gradient differently.
                let lost = page.unmatched(picture, flat: 12)
                #expect(lost <= PDFPicture.allowedPixels, "\(look): \(lost) pixels of the PDF and the SVG have no counterpart")
                // The words, but not the signs, because a reader of a PDF may separate them.
                let text = try PDFInspection(data).text
                for word in drawing.texts.flatMap({ $0.split { $0.isWhitespace } }) { #expect(text.contains(word), "\(look): \(word) in \(text)") }
                guard let target = ProcessInfo.processInfo.environment["CHART_DIFFS"] else { continue }
                let folder = URL(fileURLWithPath: target).appending(path: "svg")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = look.replacing(" ", with: "-")
                try Data(svg.utf8).write(to: folder.appending(path: "\(file).svg"))
                try data.write(to: folder.appending(path: "\(file).pdf"))
                try ChartExport.png(drawing.image(size)).write(to: folder.appending(path: "\(file).png"))
            }
        }
    }
}

/// The comparison notices another value and a missing arrow.
@MainActor @Test func svgComparisonIsSensitive() throws {
    let size = CGSize(width: 480, height: 300), appearance = try GalleryStyles.appearance(.standard, profile: .rounded)
    func scene(_ request: ChartRequest) throws -> ChartScene { try ChartScene(plan: ChartPlan(request), appearance: appearance) }
    let page = try PDFPicture.page(ChartExport.pdf(scene(request()), size: size), size: size)
    for other in [request([[100, 60], [130, 80]]), request(annotations: nil)] {
        let picture = try Pixels(SVGDrawing(ChartExport.svg(scene(other), size: size), appearance: appearance).image(size))
        #expect(page.unmatched(picture, flat: 12) > PDFPicture.allowedPixels)
    }
}

@MainActor @Test func svgHasTheFaceOfTheStyle() throws {
    let size = CGSize(width: 480, height: 300)
    let svg = try ChartExport.svg(ChartScene(plan: ChartPlan(request()), appearance: GalleryStyles.appearance(.standard, profile: .rounded)), size: size)
    #expect(svg.contains("font-family=\"'Inter', sans-serif\"") && svg.contains(">+25\u{A0}%</text>"))
    #expect(ChartExport.svgProfiles == ["keyed-measures/bar/grouped-column"])
}

@MainActor @Test func svgRefusesOtherCharts() throws {
    let appearance = try GalleryStyles.appearance(.standard, profile: .rounded), size = CGSize(width: 480, height: 300)
    let other = try GallerySamples.contractScene("keyed-measures/bar/vertical-category-column", appearance: appearance)
    #expect(throws: ChartExportError.unsupportedSVG("'keyed-measures/bar/vertical-category-column' has no SVG yet")) { try ChartExport.svg(other, size: size) }
    var table = request()
    table.dataTable = true
    #expect(throws: ChartExportError.self) { try ChartExport.svg(ChartScene(plan: ChartPlan(table), appearance: appearance), size: size) }
    #expect(throws: ChartExportError.invalidFrame) { try ChartExport.svg(ChartScene(plan: ChartPlan(request()), appearance: appearance), size: .zero) }
}

/// Draws the few elements that the export writes, from the file alone apart from the font.
@MainActor private final class SVGDrawing {
    private enum Step { case shape(CGPath, [String: String]), text(String, [String: String]) }
    private let faces: [ChartAppearance.Face]
    private var steps: [Step] = [], gradients: [String: (from: CGPoint, to: CGPoint, stops: [(Double, CGColor)])] = [:]
    private(set) var problems: [String] = []
    var texts: [String] { steps.compactMap { if case .text(let text, _) = $0 { text } else { nil } } }

    init(_ svg: String, appearance: ChartAppearance) {
        faces = TextRole.allCases.map(appearance.face)
        let events = Events(), parser = XMLParser(data: Data(svg.utf8))
        parser.delegate = events
        if !parser.parse() { problems.append("no XML") }
        var gradient = ""
        for (name, own, text) in events.elements {
            func number(_ key: String) -> Double { own[key].flatMap(Double.init) ?? 0 }
            switch name {
            case "svg", "g", "defs": continue
            case "rect": steps.append(.shape(CGPath(rect: CGRect(x: 0, y: 0, width: number("width"), height: number("height")), transform: nil), own))
            case "path": steps.append(.shape(path(own["d"] ?? ""), own))
            case "text": steps.append(.text(text, own))
            case "linearGradient":
                gradient = own["id"] ?? ""
                gradients[gradient] = (CGPoint(x: number("x1"), y: number("y1")), CGPoint(x: number("x2"), y: number("y2")), [])
            case "stop": gradients[gradient]?.stops.append((number("offset"), color(own["stop-color"], own["stop-opacity"])))
            default: problems.append("<\(name)>")
            }
        }
    }

    private final class Events: NSObject, XMLParserDelegate {
        var elements: [(name: String, own: [String: String], text: String)] = []
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) { elements.append((name, attributes, "")) }
        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if elements.last?.name == "text" { elements[elements.count - 1].text += string }
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            // The line break after an element is no part of it.
            if name == "text" { elements.append(("g", [:], "")) }
        }
    }

    private func color(_ hex: String?, _ opacity: String?) -> CGColor {
        guard let hex, hex.hasPrefix("#"), let value = Int(hex.dropFirst(), radix: 16) else { problems.append("colour \(hex ?? "none")"); return CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1) }
        return CGColor(srgbRed: Double(value >> 16) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255, alpha: opacity.flatMap(Double.init) ?? 1)
    }

    private func path(_ d: String) -> CGPath {
        let path = CGMutablePath()
        var rest = Substring(d)
        while let command = rest.popFirst() {
            let end = rest.firstIndex { "MLCZ".contains($0) } ?? rest.endIndex
            let n = rest[..<end].split(separator: " ").compactMap { Double($0) }, p = stride(from: 0, to: n.count - 1, by: 2).map { CGPoint(x: n[$0], y: n[$0 + 1]) }
            rest = rest[end...]
            switch (command, p.count) {
            case ("M", 1): path.move(to: p[0])
            case ("L", 1): path.addLine(to: p[0])
            case ("C", 3): path.addCurve(to: p[2], control1: p[0], control2: p[1])
            case ("Z", 0): path.closeSubpath()
            default: problems.append("\(command) with \(p.count) points")
            }
        }
        return path
    }

    func image(_ size: CGSize) throws -> CGImage {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw ChartExportError.missingContext }
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        for step in steps {
            context.saveGState()
            switch step {
            case .shape(let path, let own): draw(path, own, in: context, space)
            case .text(let text, let own): draw(text, own, in: context)
            }
            context.restoreGState()
        }
        guard let image = context.makeImage() else { throw ChartExportError.missingContext }
        return image
    }

    private func draw(_ path: CGPath, _ own: [String: String], in context: CGContext, _ space: CGColorSpace) {
        if let fill = own["fill"], fill.hasPrefix("url(#") {
            guard let gradient = gradients[String(fill.dropFirst(5).dropLast())], let drawn = CGGradient(colorsSpace: space, colors: gradient.stops.map(\.1) as CFArray, locations: gradient.stops.map { CGFloat($0.0) }) else {
                problems.append(fill)
                return
            }
            let box = path.boundingBoxOfPath
            func place(_ p: CGPoint) -> CGPoint { CGPoint(x: box.minX + p.x * box.width, y: box.minY + p.y * box.height) }
            context.saveGState()
            context.addPath(path)
            context.clip()
            context.drawLinearGradient(drawn, start: place(gradient.from), end: place(gradient.to), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()
        } else if own["fill"] != "none" {
            context.addPath(path)
            context.setFillColor(color(own["fill"], own["fill-opacity"]))
            context.fillPath()
        }
        guard own["stroke"] != nil else { return }
        context.addPath(path)
        context.setStrokeColor(color(own["stroke"], own["stroke-opacity"]))
        context.setLineWidth(own["stroke-width"].flatMap(Double.init) ?? 1)
        context.setLineCap(own["stroke-linecap"] == "round" ? .round : .butt)
        context.setLineJoin(own["stroke-linejoin"] == "round" ? .round : .miter)
        context.setLineDash(phase: 0, lengths: (own["stroke-dasharray"] ?? "").split(separator: " ").compactMap { Double($0).map { CGFloat($0) } })
        context.strokePath()
    }

    private func draw(_ text: String, _ own: [String: String], in context: CGContext) {
        let size = own["font-size"].flatMap(Double.init) ?? 0
        guard let face = faces.first(where: { "'\(CTFontCopyFamilyName($0.font))', sans-serif" == own["font-family"] }) else { problems.append("font \(own["font-family"] ?? "none")"); return }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateCopyWithAttributes(face.font, size, nil, nil),
            NSAttributedString.Key(kCTTrackingAttributeName as String): own["letter-spacing"].flatMap(Double.init) ?? 0,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(own["fill"], own["fill-opacity"]),
        ]))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil), anchor = own["text-anchor"] == "middle" ? 0.5 : own["text-anchor"] == "end" ? 1.0 : 0
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: (own["x"].flatMap(Double.init) ?? 0) - anchor * width, y: own["y"].flatMap(Double.init) ?? 0)
        CTLineDraw(line, context)
    }
}
