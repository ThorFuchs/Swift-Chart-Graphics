// SPDX-License-Identifier: Apache-2.0
// chart-scene-proof <output folder>
//
// Lays columns out in the shared scene with the fonts of the style and writes the SVG. On the Mac it also draws the view, the PDF
// from the SVG and the drawing with Swift Charts, and fails where text is wider than measured or where view and PDF differ.
import ChartGraphicsCore
import ChartGraphicsScene
import ChartGraphicsStyles
import enum DesignTokensCore.DiagramProfile
import DiagramKit
import Foundation
import Typography
#if canImport(CoreText)
import ChartGraphicsExport
import ChartGraphicsSwiftUI
import CoreText
import DiagramKitUI
import ImageIO
import UniformTypeIdentifiers
import VectorKit
#endif

guard CommandLine.arguments.count == 2 else { print("usage: chart-scene-proof <output>"); exit(2) }
let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let resolver = try FaceResolver.bundled()
var failures = 0

func grouped(_ values: [[Double]] = [[100, 60], [125, 80]], categories: [String] = ["2024", "2025"], segments: [String] = ["Direct", "Partner"], unit: String = "million euros", annotations: JSONValue? = nil,
             parameters: JSONValue = [:], valueBreak: JSONValue? = nil, others: JSONValue? = nil, interaction: JSONValue? = nil) -> ChartRequest {
    let data = zip(categories, values).flatMap { name, own in zip(segments, own).map { ["category": .string(name), "segment": .string($0), "value": .number($1)] as JSONValue } }
    return ChartRequest(selector: "keyed-measures/bar/grouped-column", data: .array(data),
                        context: ["unit": .string(unit), "categoryOrder": .array(categories.map { .string($0) }), "segmentOrder": .array(segments.map { .string($0) })],
                        parameters: parameters, annotations: annotations, valueBreak: valueBreak, others: others, interaction: interaction)
}
func single(_ values: [(String, Double)], unit: String = "count", annotations: JSONValue? = nil, valueBreak: JSONValue? = nil) -> ChartRequest {
    ChartRequest(selector: "keyed-measures/bar/vertical-category-column", data: .array(values.map { ["category": .string($0.0), "value": .number($0.1)] }),
                 context: ["unit": .string(unit), "categoryOrder": .array(values.map { .string($0.0) })], annotations: annotations, valueBreak: valueBreak)
}
func change(_ show: String = "percent", _ part: String = "Direct", form: String = "angled", position: String = "above") -> JSONValue {
    ["kind": "change", "from": ["category": "2024", "segment": .string(part)], "to": ["category": "2025", "segment": .string(part)], "show": .string(show), "form": .string(form), "position": .string(position)]
}

let states = ["Mecklenburg-Vorpommern", "Baden-Württemberg", "Nordrhein-Westfalen"], three: [[Double]] = [[40, 30, 20], [52, 28, 31], [70, 33, 40]]
var charts: [(name: String, request: ChartRequest)] = [
    ("grouped", try .example("keyed-measures/bar/grouped-column")), ("single", try .example("keyed-measures/bar/vertical-category-column")),
    ("change", grouped(annotations: [change()], interaction: ["hints": [["at": ["category": "2025", "segment": "Direct"], "text": "2025 with the new shop"]]])),
    ("several-changes", grouped(annotations: [change("absolute"), change("both"), change("percent", "Partner", form: "straight")])), ("middle", grouped(annotations: [change(position: "middle")])),
    ("horizontal", grouped(parameters: ["orientation": "horizontal"])), ("negative", grouped([[100, -60], [-125, 80]])),
    ("lines", grouped(annotations: [["kind": "valueLine", "at": "mean"], ["kind": "valueLine", "at": 140, "label": "Target"]])), ("break", grouped([[40, 30], [2400, 28]], valueBreak: "auto")),
    ("other", grouped(segments: ["Direct", "Other"], others: ["role": "segment", "label": "Other", "note": true, "entries": [["name": "Fairs", "value": 50], ["name": "Mail", "value": 90]]])),
    ("long-names", grouped(three, categories: states, segments: ["Direct", "Partner", "Online"])),
    ("long-names-horizontal", grouped(three, categories: states, segments: ["Direct", "Partner", "Online"], parameters: ["orientation": "horizontal"])),
    ("many", single((1...30).map { ("Region \($0)", Double($0 * 37 % 101)) })), ("days", single((1...31).map { (String($0), Double($0 * 37 % 101)) })),
    ("large-numbers", single([("Köln", 1_234_567), ("Bonn", 987_654), ("Essen", 45_000)], unit: "Einwohner")), ("small-numbers", single([("A", 0.002), ("B", 0), ("C", -0.0015)], unit: "m")),
    ("scripts", single([("東京", 14), ("القاهرة", 22), ("Αθήνα", 3), ("Zürich", 1.4)], unit: "Millionen")),
]
let sizes: [(name: String, size: SceneSize)] = [("", .init(width: 480, height: 270)), ("-small", .init(width: 240, height: 180))]
// Every other profile with its example.
charts += try DiagramScene.chartProfiles.sorted().filter { !["vertical-category-column", "grouped-column"].contains($0.split(separator: "/").last) }.map { (String($0.split(separator: "/").last ?? ""), try .example($0)) }
let square = Array(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC")!)
struct Look {
    var name: String, profile = DiagramProfile.rounded, context = ChartTheme.Context.standard, finish = ChartFinish.refined
    var values: ValuePlacement?, grid: GridDensity?, hasTable = false
    /// Whether only some charts are drawn, to show what a style can choose.
    var isChoice: Bool { values != nil || grid != nil || hasTable }
}
let looks = [Look(name: "refined"), Look(name: "dark", context: .midnight), Look(name: "plain", profile: .v1, finish: .plain)]
    + ValuePlacement.allCases.map { Look(name: "values-\($0.rawValue)", values: $0) } + GridDensity.allCases.map { Look(name: "grid-\($0.rawValue)", grid: $0) }
    + [Look(name: "table", hasTable: true), Look(name: "table-values-grid", values: .insideEnd, grid: .fine, hasTable: true), Look(name: "values-grid", values: .outsideEnd, grid: .fine),
       Look(name: "nothing", values: .hidden, grid: .hidden), Look(name: "plain-inside", profile: .v1, finish: .plain, values: .center)]
let choices: Set = ["grouped", "single", "horizontal", "negative", "change", "break", "small-numbers", "long-names", "stacked-absolute-column", "horizontal-stacked-proportion", "population-pyramid"]

for look in looks {
    var style = ChartStyle()
    (style.values, style.grid) = (look.values, look.grid)
    let theme = try ChartTheme(profile: look.profile, context: look.context).styled(style)
    var stacks: [SceneFont: FontStack] = [:]
    let typefaces = try ChartTypefaces(theme) { font, size in
        guard let query = resolver.query(familyNamed: font.family ?? "") else { print("no font \(font.family ?? "")"); exit(1) }
        let stack = try stacks[font] ?? resolver.fontStack(FaceRequest(query, weight: font.weight, size: size))
        stacks[font] = stack
        let metrics = stack.base.metrics, scale = size / Double(metrics.unitsPerEm)
        return ChartFontMetrics(ascent: metrics.ascender * scale, descent: -metrics.descender * scale) { text in
            do { return try stack.width(of: text, size: size) } catch { failures += 1; print("FAIL can't measure \(text): \(error)"); return 0 }
        }
    }
    #if canImport(CoreText)
    let squareImage = CGImageSourceCreateWithData(Data(square) as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    let fonts = SceneFonts { font, size in
        guard let name = font.family, let query = resolver.query(familyNamed: name) else { return nil }
        return try? resolver.nearestFace(query, weight: font.weight).coreTextFont(size: size)
    }
    let appearance = try ChartAppearance(theme: theme)
    #endif
    for (chart, plain) in charts where !look.isChoice || choices.contains(chart) {
        var request = plain
        if look.hasTable { request.dataTable = true }
        let plan = try ChartPlan(request)
        // Pictures that an example only names are a plain square.
        let pictures = Dictionary(uniqueKeysWithValues: plan.assets.map { ($0, ScenePicture(png: square)) })
        for (suffix, size) in sizes { try pooled {
            let name = "\(chart)-\(look.name)\(suffix)", title = chart == "change" ? "Sales by channel" : nil
            var scene: DiagramScene
            do { scene = try DiagramScene(plan, theme: theme, typefaces: typefaces, size: size, options: .init(finish: look.finish, title: title), pictures: pictures) }
            catch ChartSceneError.dataTableNeeds(let needed) {
                print("\(name): the table needs \(Int(needed.width)) x \(Int(needed.height))")
                scene = try DiagramScene(plan, theme: theme, typefaces: typefaces, size: needed, options: .init(finish: look.finish, title: title), pictures: pictures)
            }
            // Only the fallbacks that these labels need, so that the SVG doesn't name the others.
            var files: [Data] = []
            for (key, font) in scene.resources.fonts {
                guard let stack = stacks[font] else { continue }
                let faces = stack.faces(for: scene.nodes.compactMap { if case .text(let text) = $0, text.font == key { text.string } else { nil } }), used = faces.dropFirst().compactMap(\.familyName)
                if !used.isEmpty { scene.resources.fonts[key]?.fallbacks = used }
                for face in faces where !files.contains(face.fontData) { files.append(face.fontData) }
            }
            for (i, file) in files.enumerated() { try file.write(to: output.appendingPathComponent("\(name)-\(i).otf")) }
            let svg = scene.svg()
            try svg.write(to: output.appendingPathComponent(name + ".svg"), atomically: true, encoding: .utf8)
            let problems = problems(scene)
            if !problems.isEmpty { failures += 1; print("FAIL \(name): \(problems.joined(separator: "; "))") }
            #if canImport(CoreText)
            var worst = 0.0
            for case .text(let text) in scene.nodes { worst = max(worst, abs(ScenePainter(scene, fonts: fonts).width(of: text) - text.width)) }
            let pdf = try VectorRenderer(fonts: .init(fonts: files, sansSerif: files.isEmpty ? nil : 0)).pdf(from: svg)
            guard let view = ScenePainter(scene, fonts: fonts).image(), let printed = bitmap(pdf.data, width: view.width, height: view.height) else { failures += 1; print("FAIL \(name): no image"); return }
            try save(view, to: output.appendingPathComponent(name + ".view.png"))
            try save(printed, to: output.appendingPathComponent(name + ".pdf.png"))
            // The drawing before this one has no such choices.
            if !look.isChoice {
                let before = try ChartScene(plan: plan, appearance: appearance, options: .init(title: title, finish: look.finish), assets: pictures.compactMapValues { _ in squareImage })
                try save(ChartExport.image(before, size: CGSize(width: size.width, height: size.height), scale: 2), to: output.appendingPathComponent(name + ".charts.png"))
            }
            let share = difference(view, printed), isGood = worst < 0.25 && share < 0.002
            if !isGood { failures += 1 }
            print("\(isGood ? "ok  " : "FAIL") \(name): text off by at most \(String(format: "%.3f", worst)) pt, \(String(format: "%.3f", share * 100)) % of the pixels differ")
            #endif
        } }
    }
}
print(failures == 0 ? "all charts are good" : "\(failures) failures")
exit(failures == 0 ? 0 : 1)

/// Gives the memory of every picture back before the next one.
func pooled(_ body: () throws -> Void) rethrows {
    #if canImport(CoreText)
    try autoreleasepool(invoking: body)
    #else
    try body()
    #endif
}

/// Texts that cover each other or leave the drawing.
func problems(_ scene: DiagramScene) -> [String] {
    var out: [String] = [], boxes: [(text: String, box: SceneRect)] = []
    for case .text(let text) in scene.nodes {
        let left = switch text.anchor { case .left: text.position.x; case .center: text.position.x - text.width / 2; case .right: text.position.x - text.width }
        // From the baseline to the height of a capital letter.
        var box = SceneRect(x: left, y: text.position.y - text.size * 0.7, width: text.width, height: text.size * 0.7)
        if text.rotation == 90 { box = SceneRect(x: text.position.x, y: text.position.y, width: text.size * 0.7, height: text.width) }
        if box.x < -0.01 || box.y < -0.01 || box.maxX > scene.size.width + 0.01 || box.maxY > scene.size.height + 0.01 { out.append("'\(text.string)' leaves the drawing") }
        for other in boxes where other.box.x < box.maxX - 0.01 && box.x < other.box.maxX - 0.01 && other.box.y < box.maxY - 0.01 && box.y < other.box.maxY - 0.01 { out.append("'\(text.string)' covers '\(other.text)'") }
        boxes.append((text.string, box))
    }
    return out
}

#if canImport(CoreText)
func context(_ width: Int, _ height: Int) -> CGContext {
    CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

func bitmap(_ pdf: Data, width: Int, height: Int) -> CGImage? {
    guard let provider = CGDataProvider(data: pdf as CFData), let page = CGPDFDocument(provider)?.page(at: 1) else { return nil }
    let context = context(width, height), box = page.getBoxRect(.mediaBox)
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill([CGRect(x: 0, y: 0, width: width, height: height)])
    context.translateBy(x: 0, y: Double(height) - 2 * box.height)
    context.scaleBy(x: 2, y: 2)
    context.drawPDFPage(page)
    return context.makeImage()
}

/// The share of pixels that are far from every pixel at the same place or right beside it in the other image, so that smoothing doesn't count.
func difference(_ a: CGImage, _ b: CGImage) -> Double {
    func grays(_ image: CGImage) -> [Int] {
        let context = context(image.width, image.height)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        return (0..<image.width * image.height).map { (Int(bytes[$0 * 4]) + Int(bytes[$0 * 4 + 1]) + Int(bytes[$0 * 4 + 2])) / 3 }
    }
    let width = a.width, height = a.height, one = grays(a), two = grays(b)
    func far(_ x: Int, _ y: Int, _ from: [Int], _ to: [Int]) -> Bool {
        let value = from[y * width + x]
        for row in max(0, y - 1)...min(height - 1, y + 1) {
            for column in max(0, x - 1)...min(width - 1, x + 1) where abs(to[row * width + column] - value) <= 64 { return false }
        }
        return true
    }
    var count = 0
    for y in 0..<height { for x in 0..<width where far(x, y, one, two) || far(x, y, two, one) { count += 1 } }
    return Double(count) / Double(width * height)
}

func save(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
}
#endif
