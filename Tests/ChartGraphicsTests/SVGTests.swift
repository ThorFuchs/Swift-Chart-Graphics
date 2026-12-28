// SPDX-License-Identifier: Apache-2.0
@testable import ChartGraphicsCore
@testable import ChartGraphicsStyles
import enum ChartGraphicsCore.JSONValue
import enum DesignTokensCore.DiagramProfile
import Foundation
import Testing
#if canImport(FoundationXML)
import FoundationXML
#endif

private let grouped = "keyed-measures/bar/grouped-column"

private func measure(_ text: String, _ role: TextRole) -> (width: Double, height: Double) { (Double(text.count) * 6.5, 15) }

private func request(target: Double = 125, categories: [String] = ["2024", "2025"], segments: [String] = ["Direct", "Partner"], show: [String] = ["percent"], parameters: JSONValue = [:],
                     dataTable: JSONValue? = nil) -> ChartRequest {
    let values = [[100, 60], [target, 80]]
    let data = zip(categories, values).flatMap { name, own in zip(segments, own).map { ["category": .string(name), "segment": .string($0), "value": .number($1)] as JSONValue } }
    func end(_ i: Int) -> JSONValue { ["category": .string(categories[i]), "segment": .string(segments[0])] }
    return ChartRequest(selector: grouped, data: .array(data), context: ["unit": "million euros", "categoryOrder": .array(categories.map { .string($0) }), "segmentOrder": .array(segments.map { .string($0) })],
                        parameters: parameters, annotations: .array(show.map { ["kind": "change", "from": end(0), "to": end(1), "show": .string($0)] }), dataTable: dataTable)
}

/// The writer with a fixed face and plot. On Apple platforms both come from the drawing.
private func svg(_ request: ChartRequest, _ profile: DiagramProfile = .rounded, _ context: ChartTheme.Context = .standard, _ finish: ChartFinish = .refined, title: String? = nil,
                 keys: Bool = false) throws -> String {
    let plan = try ChartPlan(request), theme = try ChartTheme(profile: profile, context: context)
    var colors = try theme.palette(for: plan)
    colors[.muted] = try theme.color(.muted)
    var starts: [ColorRole: ChartRGB] = [:]
    for role in colors.keys { starts[role] = try theme.gradientStart(role) }
    let finished = plan.finished(0, finish, width: 456, height: 253, measure: measure)
    let face = ChartSVG.Face(family: "Inter", size: 12, weight: 400, pitch: 15, ascent: 12, height: 15)
    return try ChartSVG(plan: plan, finish: finish, title: title, showsNotes: false, keys: keys, width: 480, height: 300, finished: finished, plot: PlanRect(x: 40, y: 60, width: 420, height: 200),
                        axisLabels: .horizontal, faces: Dictionary(uniqueKeysWithValues: TextRole.allCases.map { ($0, face) }), measure: measure, colors: colors, starts: starts, fills: [:],
                        marks: MarkShape(theme.shape), lineWidth: theme.strokeWidthPoints).document()
}

/// What an XML reader finds in the file.
private final class Reader: NSObject, XMLParserDelegate {
    var names: Set<String> = [], ids: [String] = [], texts: [String] = [], attributes: [(String, String)] = [], fails = false
    init(_ svg: String) {
        super.init()
        let parser = XMLParser(data: Data(svg.utf8))
        parser.delegate = self
        fails = !parser.parse()
    }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes own: [String: String]) {
        names.insert(name)
        if let id = own["id"] { ids.append(id) }
        if name == "text" { texts.append("") }
        attributes += own.map { ($0.key, $0.value) }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { if !texts.isEmpty { texts[texts.count - 1] += string } }
    var written: [String] { texts.map { $0.trimmingCharacters(in: .newlines) } }
}

@Test func svgHoldsEveryLabelAndTheChange() throws {
    for finish in [ChartFinish.refined, .plain] {
        for (target, change) in [(125.0, "+25\u{A0}%"), (130, "+30\u{A0}%")] {
            let read = Reader(try svg(request(target: target), .rounded, .standard, finish))
            #expect(!read.fails)
            #expect(Set(["2024", "2025", "Direct", "Partner", "million euros", change]).isSubset(of: read.written), "\(read.written)")
            if finish == .refined { #expect(Set(["100", "60", "80", String(Int(target))]).isSubset(of: read.written), "\(read.written)") }
        }
    }
}

/// The member that stands for several small ones is grey, and its entries stand below the plot.
@Test func svgHoldsTheEntriesOfOther() throws {
    var own = request(segments: ["Direct", "Other"])
    own.others = ["role": "segment", "label": "Other", "note": true, "entries": [["name": "Fairs", "value": 50], ["name": "Mail", "value": 90]]]
    for finish in [ChartFinish.refined, .plain] {
        let drawn = try svg(own, .v1, .standard, finish), theme = try ChartTheme(profile: .v1, context: .standard)
        #expect(Reader(drawn).written.contains("Other: Mail\u{A0}90, Fairs\u{A0}50"), "\(Reader(drawn).written)")
        let grey = "fill=\"\(ChartSVG.hex(try theme.color(.gathered)))\""
        #expect(drawn.split(separator: "\n").count { $0.contains("id=\"bar-") && $0.contains("Other") && $0.contains(grey) } == 2)
    }
}

@Test func svgIsVectorAndTextOnly() throws {
    for profile in [DiagramProfile.v1, .rounded] {
        let read = Reader(try svg(request(), profile))
        #expect(read.names.isSubset(of: ["svg", "defs", "linearGradient", "stop", "rect", "path", "g", "text"]), "\(read.names)")
        #expect(read.attributes.allSatisfy { !$0.0.contains("href") && !$0.0.hasPrefix("on") })
        // The only addresses are gradients of the same file.
        #expect(read.attributes.filter { $0.1.contains("url(") }.allSatisfy { $0.1.hasPrefix("url(#gradient-") && read.ids.contains(String($0.1.dropFirst(5).dropLast())) })
    }
}

@Test func svgIdentifiersComeFromTheKeys() throws {
    let bars = ["bar-2024-Direct", "bar-2024-Partner", "bar-2025-Direct", "bar-2025-Partner"], change = "change-2024-Direct-2025-Direct"
    func ids(_ request: ChartRequest) throws -> [String] { Reader(try svg(request)).ids.filter { !$0.hasPrefix("gradient") } }
    #expect(try Set(ids(request())) == Set(bars + [change, change + "-label"]))
    // Other values and another order of the rows change none of them.
    var turned = request(target: 130)
    turned.data = .array(try #require(turned.data.arrayValue).reversed())
    #expect(try Set(ids(turned)) == Set(ids(request())))
    // Two arrows between the same marks, and keys that only differ in signs.
    let twice = try ids(request(show: ["percent", "absolute"]))
    #expect(twice.contains(change + "-2") && Set(twice).count == twice.count)
    let signs = try ids(request(categories: ["a-b", "a b"], segments: ["c", "b-c"]))
    #expect(Set(signs).count == signs.count && signs.contains("bar-a_2Db-c") && signs.contains("bar-a_20b-b_2Dc"))
    #expect(ChartSVG.identifier("bar", ["Köln", "1_2"]) == "bar-K_C3_B6ln-1_5F2")
}

@Test func svgEscapesTheTextOfTheHost() throws {
    let names = ["A & <B>", "\"C\" ]]>"]
    let read = Reader(try svg(request(categories: names, segments: ["x\u{1}y", "z"]), title: "Q1 < Q2"))
    #expect(!read.fails)
    #expect(Set(names + ["xy", "Q1 < Q2"]).isSubset(of: read.written), "\(read.written)")
}

@Test func svgRefusesWhatItCannotDraw() throws {
    func refusal(_ make: () throws -> Void) -> String {
        do { try make(); return "accepted" } catch let gap as ChartSVG.Unsupported { return gap.reason } catch { return "\(error)" }
    }
    for profile in try ChartProfile.catalog() where profile.id != grouped {
        let plan = try ChartPlan(.example(profile.id))
        #expect(refusal { try ChartSVG.check(plan) }.contains(profile.id))
    }
    #expect(refusal { try ChartSVG.check(ChartPlan(request())) } == "accepted")
    #expect(refusal { _ = try svg(request(dataTable: true)) }.contains("data table"))
    #expect(refusal { _ = try svg(request(), keys: true) }.contains("letters"))
}

@Test func svgFollowsTheTheme() throws {
    let light = try svg(request(), .rounded, .standard), dark = try svg(request(), .rounded, .midnight)
    #expect(light != dark && light.contains("fill=\"#ffffff\"/>") && light.contains("<linearGradient") && dark.contains("<linearGradient"))
    #expect(try !svg(request(), .v1).contains("<linearGradient"))
}

@Test func svgNumbersAreShort() {
    let pairs: [(Double, String)] = [(0, "0"), (-0.0001, "0"), (12, "12"), (12.5, "12.5"), (-3.04, "-3.04"), (1.0005, "1.001"), (0.999_9, "1"), (.infinity, "0")]
    for (value, text) in pairs { #expect(ChartSVG.number(value) == text) }
}

@Test func svgCornersStayWithinTheMark() {
    let box = PlanRect(x: 10, y: 20, width: 40, height: 60)
    #expect(ChartSVG.outline(box, [0, 0, 0, 0]) == "M10 20L50 20L50 80L10 80Z")
    // Round above, square on the baseline.
    let round = ChartSVG.outline(box, [6, 6, 0, 0])
    #expect(round.contains("L50 80L10 80Z") && round.hasPrefix("M10 29.172"))
    // Too short for the long bend.
    #expect(ChartSVG.outline(PlanRect(x: 0, y: 0, width: 12, height: 40), [6, 6, 6, 6]).hasPrefix("M0 6C0 2.686"))
}

/// The colours that SwiftUI drew in a PDF, from the upper end of a blue bar to the lower one.
@Test func svgGradientsFollowSwiftUI() throws {
    let file = try svg(request()), line = try #require(file.split(separator: "\n").first { $0.contains("<linearGradient") && $0.contains("#0088ff") })
    let drawn = line.components(separatedBy: "stop-color=\"#").dropFirst().compactMap { Int($0.prefix(6), radix: 16) }
    let pdf = [0x3DA5FF, 0x37A1FF, 0x339EFF, 0x2F9AFF, 0x2896FF, 0x1F93FF, 0x178FFF, 0x108BFF, 0x0088FF]
    #expect(drawn.count == pdf.count)
    for (a, b) in zip(drawn, pdf) { for shift in [0, 8, 16] { #expect(abs((a >> shift & 255) - (b >> shift & 255)) <= 6, "\(String(a, radix: 16)) \(String(b, radix: 16))") } }
}
