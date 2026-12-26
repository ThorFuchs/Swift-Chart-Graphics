// SPDX-License-Identifier: Apache-2.0
import Accessibility
@testable import ChartGraphicsSwiftUI
import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsStyles
import CoreGraphics
import CoreText
import DesignTokens
import DocumentStyleTokens
import Foundation
import SwiftUI
import Testing

private func selectors() -> [String] { ((try? ChartProfile.catalog()) ?? []).map(\.id) }
private let columns = "keyed-measures/bar/vertical-category-column"

/// Small and large pages draw the same plan. Nothing turns into pixels and nothing leaves the page.
@MainActor @Test(arguments: selectors()) func otherFrames(_ selector: String) throws {
    let scene = try GallerySamples.scene(selector, appearance: GalleryStyles.appearance(.standard), options: ChartOptions(redundancyKeys: true, finish: .plain))
    for size in [CGSize(width: 300, height: 220), CGSize(width: 1200, height: 800)] {
        let pdf = try PDFInspection(ChartExport.pdf(scene, size: size))
        #expect(pdf.width == size.width && pdf.height == size.height && pdf.pages == 1)
        #expect(pdf.rasters.count <= scene.plan.assets.count)
        for panel in scene.log.panels.values {
            #expect(panel.deviation < 0.5, "\(size) \(panel)")
            #expect(panel.plotFrame.width > 20 && panel.plotFrame.height > 20, "\(size) \(panel)")
        }
    }
}

@MainActor @Test func everyTextRoleHasItsVerifiedFace() throws {
    let appearance = try GalleryStyles.appearance(.standard)
    #expect(appearance.runs.count == 8)
    #expect(appearance.runs.allSatisfy { $0.sizePoints == 12 && $0.face.postScriptName == "SourceSans3-Regular" })
    for role in TextRole.allCases {
        let face = appearance.face(role)
        #expect(CTFontCopyPostScriptName(face.font) as String == "SourceSans3-Regular")
        #expect(face.lineHeight == 15)
    }
    // Changed bytes are refused, whatever the font calls itself.
    let url = try #require(CTFontCopyAttribute(appearance.face(.axisLabel).font, kCTFontURLAttribute) as? URL)
    var bytes = try Data(contentsOf: url)
    let digest = ResourceDigest.sha256(bytes)
    _ = try ChartAppearance.descriptor(bytes, url: url, sha256: digest, index: 0, role: "axisLabel")
    bytes[bytes.count / 2] ^= 1
    #expect(throws: ChartThemeError.unverifiedFace("axisLabel")) {
        _ = try ChartAppearance.descriptor(bytes, url: url, sha256: digest, index: 0, role: "axisLabel")
    }
}

/// A family of the host replaces the faces of every role. One that Swift-Fonts does not have leaves those of the profile.
@MainActor @Test func aStyleBringsItsOwnFont() throws {
    let theme = try ChartTheme(profile: .rounded, context: .standard), plain = try ChartAppearance(theme: theme)
    let own = try ChartAppearance(theme: theme.styled(ChartStyle(fontFamily: "Cascadia Mono")))
    #expect(own.runs.count == 8 && own.runs.allSatisfy { $0.face.postScriptName.hasPrefix("CascadiaMono") })
    #expect(own.runs.map(\.sizePoints) == plain.runs.map(\.sizePoints))
    #expect(try ChartAppearance(theme: theme.styled(ChartStyle(fontFamily: "No Such Font"))).runs == plain.runs)
    let plan = try ChartPlan(.example(columns)), size = CGSize(width: 480, height: 300)
    let pdf = try PDFInspection(ChartExport.pdf(ChartScene(plan: plan, appearance: own), size: size))
    let embedded = !pdf.fonts.isEmpty && pdf.fonts.allSatisfy { $0.embedded && $0.name.contains("CascadiaMono") }
    #expect(embedded, "\(pdf.fonts)")
    #expect(try ChartScene(plan: plan, appearance: own).renderKey(size: size, output: "pdf") != ChartScene(plan: plan, appearance: plain).renderKey(size: size, output: "pdf"))
}

/// Patterns and gradients are drawings in the PDF too, not pixels.
@MainActor @Test(arguments: ["keyed-measures/bar/vertical-category-column", "keyed-measures/bar/stacked-absolute-column"]) func fillsStayVectors(_ selector: String) throws {
    var style = ChartStyle()
    style.fills = [.pattern("stripes.diagonal", size: 8), .gradient(stops: [.init(offset: 0, color: ChartRGB(red: 1, green: 1, blue: 1)), .init(offset: 1, color: ChartRGB(red: 0, green: 0, blue: 1))]), .pattern("dots.fine", size: 8)]
    let theme = try ChartTheme(profile: .rounded, context: .standard), plan = try ChartPlan(.example(selector))
    let filled = try ChartScene(plan: plan, appearance: ChartAppearance(theme: theme.styled(style))), plain = try ChartScene(plan: plan, appearance: ChartAppearance(theme: theme))
    let size = CGSize(width: 480, height: 300), pdf = try PDFInspection(ChartExport.pdf(filled, size: size))
    #expect(pdf.pages == 1 && pdf.rasters.isEmpty, "\(pdf.rasters)")
    #expect(try filled.renderKey(size: size, output: "pdf") != plain.renderKey(size: size, output: "pdf"))
    let (page, picture) = try PDFPicture.both(filled)
    // A page and a picture may start a pattern at different places, so squares that hold whole tiles are compared.
    let far = try #require(page.farthestSquare(picture, side: 16))
    #expect(far <= 12, "\(far) of 255")
}

/// Inter is a variable font. Every role is drawn at the coordinates that the style resolved, not at the first instance in the file.
@MainActor @Test(arguments: ChartTheme.Context.allCases) func roundedRolesStandAtTheirCoordinates(_ context: ChartTheme.Context) throws {
    let appearance = try GalleryStyles.appearance(context, profile: .rounded)
    #expect(appearance.runs.count == 8)
    for role in TextRole.allCases {
        let run = try #require(appearance.runs.first { $0.role == ChartTheme.typographyPath(role) })
        #expect(run.face.postScriptName == "Inter-Regular")
        #expect(run.face.variation.map(\.tag) == ["opsz", "wght"])
        let font = appearance.face(role).font
        #expect(CTFontCopyFamilyName(font) as String == "Inter")
        #expect(ChartAppearance.coordinates(of: font, for: run.face.variation) == run.face.variation)
        #expect(run.face.variation.last?.value == Double(run.face.weight))
    }
}

/// Without its binding or its font pack a role gets no other face.
@MainActor @Test func missingFacesAreRefused() throws {
    let theme = try ChartTheme(profile: .v1, context: .standard), path = ChartTheme.typographyPath(.axisLabel)
    let bindings = try theme.profile.fontBindings()
    #expect(throws: ChartThemeError.unverifiedFace(path.description)) { _ = try ChartAppearance(theme: theme, bindings: bindings) { _ in nil } }
    var unbound = bindings
    unbound.bindings[path] = nil
    #expect(throws: TypographyResolutionError.unboundRole(path)) { _ = try ChartAppearance(theme: theme, bindings: unbound) { _ in nil } }
}

/// The same scene gives the same PDF every time, apart from the date and the identifier that the system writes into it.
@MainActor @Test(arguments: selectors()) func pdfRepeats(_ selector: String) throws {
    let scene = try GallerySamples.scene(selector, appearance: GalleryStyles.appearance(.standard))
    let first = try undatedPDF(scene)
    for _ in 0..<5 { #expect(try undatedPDF(scene) == first) }
}

/// Text that was drawn before in another style brings no second copy of its font.
@MainActor @Test(arguments: selectors()) func stylesShareTheirFonts(_ selector: String) throws {
    let counts = try ChartTheme.Context.allCases.map { context in
        let pdf = try undatedPDF(GallerySamples.scene(selector, appearance: GalleryStyles.appearance(context)))
        return String(decoding: pdf, as: UTF8.self).components(separatedBy: "/FontFile").count - 1
    }
    #expect(counts[0] > 0)
    #expect(Set(counts).count == 1, "\(counts)")
}

/// A style that is loaded again gives the same PDF.
@MainActor @Test(arguments: ChartTheme.Context.allCases) func pdfRepeatsWithAFreshStyle(_ context: ChartTheme.Context) throws {
    func page() throws -> Data {
        try undatedPDF(GallerySamples.scene("fields/field-raster/categorical-field-raster", appearance: ChartAppearance(theme: ChartTheme(profile: .v1, context: context))))
    }
    let first = try page()
    for _ in 0..<10 { #expect(try page() == first) }
}

@MainActor private func undatedPDF(_ scene: ChartScene) throws -> Data {
    var bytes = try ChartExport.pdf(scene, size: CGSize(width: 480, height: 270))
    for (start, end) in [("(D:", ")"), ("/ID", "]")] {
        var from = bytes.startIndex
        while let open = bytes.range(of: Data(start.utf8), in: from..<bytes.endIndex),
              let close = bytes.range(of: Data(end.utf8), in: open.upperBound..<bytes.endIndex) {
            bytes.removeSubrange(open.upperBound..<close.lowerBound)
            from = open.upperBound
        }
    }
    return bytes
}

/// Names that two lines do not hold are reported, never cut in silence.
@MainActor @Test func shortenedNamesAreReported() throws {
    let selector = "keyed-measures/bar/horizontal-ranked-bar"
    let long = "An exceptionally long category name that nobody could fit beside a plot of this width, not even on two lines"
    var request = try ChartRequest.example(selector)
    request.data = [["category": .string(long), "value": 27], ["category": "Design", "value": 18]]
    request.context = ["unit": "count", "categoryOrder": [.string(long), "Design"]]
    let appearance = try GalleryStyles.appearance(.standard), size = CGSize(width: 480, height: 270)
    let scene = try ChartScene(plan: ChartPlan(request), appearance: appearance, options: ChartOptions(finish: .plain)), plain = try GallerySamples.scene(selector, appearance: appearance)
    _ = try ChartExport.image(scene, size: size)
    _ = try ChartExport.image(plain, size: size)
    #expect(scene.log.panels[0]?.shortenedNames == [long])
    #expect(plain.log.panels[0]?.shortenedNames == [])
}

@MainActor @Test func sceneFailsBeforeDrawing() throws {
    let appearance = try GalleryStyles.appearance(.standard)
    let images = try ChartPlan(.example("multivariate-observations/scatter/image-scatter"))
    let first = try #require(images.assets.sorted().first)
    #expect(throws: ChartThemeError.missingAsset(first)) { _ = try ChartScene(plan: images, appearance: appearance) }
    var request = try ChartRequest.example("multivariate-observations/scatter/grouped-scatter")
    request.data = .array((0..<5).map { ["group": .string("G\($0)"), "x": .number(Double($0)), "y": 1] })
    let crowded = try ChartPlan(request)
    #expect(throws: ChartThemeError.paletteOverflow(requested: 5, available: 3)) { _ = try ChartScene(plan: crowded, appearance: appearance) }
}

@MainActor @Test func selectionIsTransient() throws {
    let scene = try GallerySamples.scene(columns, appearance: GalleryStyles.appearance(.standard))
    let size = CGSize(width: 480, height: 270)
    // The renderer blends the same drawing with differences of one step in 255, with or without a selection. Nothing larger is allowed.
    let before = try Pixels(ChartExport.image(scene, size: size))
    #expect(try Pixels(ChartExport.image(scene, size: size)).largestStep(before) <= 1)
    let renderer = ImageRenderer(content: ChartView(scene, selection: .constant(1)).frame(width: 480, height: 270))
    renderer.isOpaque = true
    #expect(try Pixels(#require(renderer.cgImage)).largestStep(before) > 100)
    #expect(try Pixels(ChartExport.image(scene, size: size)).largestStep(before) <= 1)

    let items = scene.plan.items
    #expect(ChartSelection.step(items, nil, by: 1) == items.first?.id)
    #expect(ChartSelection.step(items, nil, by: -1) == items.last?.id)
    #expect(ChartSelection.step(items, items[0].id, by: 1) == items[1].id)
    #expect(ChartSelection.step(items, items.last?.id, by: 1) == items.last?.id)
    #expect(ChartSelection.step([], nil, by: 1) == nil)

}

/// A click on an item's own position selects that item, or another one at exactly the same place.
@MainActor @Test(arguments: selectors()) func everyItemCanBeSelected(_ selector: String) throws {
    let scene = try GallerySamples.scene(selector, appearance: GalleryStyles.appearance(.standard))
    let size = scene.plan.sourceFrame.pointSize
    _ = try ChartExport.image(scene, size: CGSize(width: size.width, height: size.height))
    var passed = !scene.plan.items.isEmpty
    for item in scene.plan.items {
        let t = PlotTransform(panel: scene.plan.panels[item.panel], frame: try #require(scene.log.panels[item.panel]).plotFrame)
        let hit = t.nearest(scene.plan.items.filter { $0.panel == item.panel }, to: try #require(t.point(item.x, item.y)))
        let right = hit?.id == item.id || (hit?.x == item.x && hit?.y == item.y)
        #expect(right, "\(item) selects \(String(describing: hit))")
        passed = passed && right
    }
    EvidenceLog.record("selection", selector, passed: passed)
}

@MainActor @Test func renderKeySeesEveryInput() throws {
    let size = CGSize(width: 480, height: 270)
    let standard = try GalleryStyles.appearance(.standard)
    let plan = try ChartPlan(.example(columns))
    var keys = [try ChartScene(plan: plan, appearance: standard).renderKey(size: size, output: "pdf")]
    #expect(try ChartScene(plan: plan, appearance: standard).renderKey(size: size, output: "pdf") == keys[0])
    keys.append(try ChartScene(plan: plan, appearance: standard).renderKey(size: size, output: "png@1"))
    keys.append(try ChartScene(plan: plan, appearance: standard).renderKey(size: CGSize(width: 481, height: 270), output: "pdf"))
    keys.append(try ChartScene(plan: plan, appearance: GalleryStyles.appearance(.midnight)).renderKey(size: size, output: "pdf"))
    let plain = try ChartAppearance(theme: ChartTheme(profile: .v1, context: .standard, scales: nil))
    keys.append(try ChartScene(plan: plan, appearance: GalleryStyles.appearance(.standard, profile: .rounded)).renderKey(size: size, output: "pdf"))
    keys.append(try ChartScene(plan: plan, appearance: plain).renderKey(size: size, output: "pdf"))
    keys.append(try ChartScene(plan: plan, appearance: standard, options: ChartOptions(redundancyKeys: true)).renderKey(size: size, output: "pdf"))
    keys.append(try ChartScene(plan: plan, appearance: standard, options: ChartOptions(finish: .plain)).renderKey(size: size, output: "pdf"))
    keys.append(try ChartScene(plan: plan, appearance: standard, options: ChartOptions(showsNotes: true)).renderKey(size: size, output: "pdf"))
    var request = try ChartRequest.example(columns)
    request.parameters = ["grid": .bool(false)]
    keys.append(try ChartScene(plan: ChartPlan(request), appearance: standard).renderKey(size: size, output: "pdf"))
    #expect(Set(keys).count == keys.count)
}

/// A gap in a matrix has its own colour on screen and in the PDF, in every theme. Without chart scales only the heatmap is refused.
@MainActor @Test(arguments: ChartTheme.Context.allCases) func gapsAndZeroLookDifferent(_ context: ChartTheme.Context) throws {
    let heatmap = "indexed-grids/heatmap-records/categorical-heatmap"
    let appearance = try GalleryStyles.appearance(context), theme = appearance.theme
    let plan = try ChartPlan(.example(heatmap))
    let scene = try ChartScene(plan: plan, appearance: appearance)
    #expect(plan.colorRoles.contains { $0.isQuantitative })
    #expect(try theme.color(.missing) != theme.color(.sequential(0)) && theme.color(.missing) != theme.color(.diverging(0)))
    #expect(try !ChartExport.pdf(scene, size: CGSize(width: 480, height: 270)).isEmpty)
    let plain = try ChartAppearance(theme: ChartTheme(profile: .v1, context: context, scales: nil))
    #expect(throws: ChartThemeError.self) { _ = try ChartScene(plan: plan, appearance: plain) }
    #expect(throws: Never.self) { _ = try ChartScene(plan: ChartPlan(.example(columns)), appearance: plain) }
}

@MainActor @Test(arguments: selectors()) func assistiveDescription(_ selector: String) throws {
    let plan = try ChartPlan(.example(selector))
    #expect(plan.items.allSatisfy { !$0.label.isEmpty && !$0.value.isEmpty }, "\(plan.items)")
    if let graph = AudioGraph(plan) {
        let descriptor = graph.makeChartDescriptor()
        #expect(descriptor.summary == plan.summary)
        #expect(!descriptor.series.isEmpty)
        #expect(descriptor.yAxis?.range.lowerBound ?? 1 < descriptor.yAxis?.range.upperBound ?? 0)
    }
}

@Test func exportRefusesImpossibleFrames() async throws {
    try await MainActor.run {
        let scene = try GallerySamples.scene(columns, appearance: GalleryStyles.appearance(.standard))
        for size in [CGSize(width: 0, height: 10), CGSize(width: 10, height: -1), CGSize(width: CGFloat.nan, height: 10), CGSize(width: 9000, height: 10)] {
            #expect(throws: ChartExportError.invalidFrame) { _ = try ChartExport.pdf(scene, size: size) }
        }
        #expect(throws: ChartExportError.invalidScale) { _ = try ChartExport.image(scene, size: CGSize(width: 480, height: 270), scale: 100) }
    }
}

#if os(macOS)
import AppKit

/// The hosted view exposes the summary and one element per item to assistive technology.
@MainActor @Test(.serialized, arguments: selectors())
func hostedAccessibilityTree(_ selector: String) async throws {
    let scene = try GallerySamples.scene(selector, appearance: GalleryStyles.appearance(.standard))
    let host = NSHostingView(rootView: ChartView(scene, selection: .constant(nil)).frame(width: 480, height: 270))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 270), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    // SwiftUI builds the tree only while something asks for it. An assistive app sets this attribute on the application;
    // the test sets it on its own process, which needs no permission.
    let enable = NSSelectorFromString("accessibilitySetValue:forAttribute:")
    try #require(NSApplication.shared.responds(to: enable))
    NSApplication.shared.perform(enable, with: NSNumber(value: true), with: "AXEnhancedUserInterface" as NSString)
    defer { NSApplication.shared.perform(enable, with: NSNumber(value: false), with: "AXEnhancedUserInterface" as NSString) }

    /// SwiftUI's nodes answer the accessibility messages without declaring the protocol.
    func read(_ node: NSObject, _ name: String) -> Any? {
        let selector = NSSelectorFromString(name)
        return node.responds(to: selector) ? node.perform(selector)?.takeUnretainedValue() : nil
    }
    var nodes: [(label: String, value: String?)] = []
    func visit(_ node: NSObject, _ depth: Int) {
        guard depth < 12 else { return }
        if let label = read(node, "accessibilityLabel") as? String { nodes.append((label, read(node, "accessibilityValue") as? String)) }
        for child in read(node, "accessibilityChildren") as? [NSObject] ?? [] { visit(child, depth + 1) }
    }
    for _ in 0..<40 where nodes.isEmpty {
        try await Task.sleep(for: .milliseconds(50))
        visit(host, 0)
    }
    #expect(nodes.first?.label == scene.plan.summary, "\(nodes)")
    #expect(nodes.dropFirst().map(\.label) == scene.plan.items.map(\.label), "\(nodes)")
    #expect(nodes.dropFirst().map(\.value) == scene.plan.items.map(\.value), "\(nodes)")
    EvidenceLog.record("accessibility-tree", selector, passed: nodes.first?.label == scene.plan.summary && nodes.dropFirst().map(\.label) == scene.plan.items.map(\.label)
        && nodes.dropFirst().map(\.value) == scene.plan.items.map(\.value))
}
#endif
