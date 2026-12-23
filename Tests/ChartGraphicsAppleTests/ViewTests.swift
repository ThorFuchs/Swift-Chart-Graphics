// SPDX-License-Identifier: Apache-2.0
import Accessibility
@testable import ChartGraphicsSwiftUI
import ChartGraphicsCore
import ChartGraphicsExport
import ChartGraphicsGallery
import ChartGraphicsStyles
import CoreGraphics
import CoreText
import DocumentStyleTokens
import Foundation
import SwiftUI
import Testing

private func selectors() -> [String] { ((try? ChartProfile.catalog()) ?? []).map(\.id) }
private let columns = "keyed-measures/bar/vertical-category-column"

/// Small and large pages draw the same plan. Nothing turns into pixels and nothing leaves the page.
@MainActor @Test(arguments: selectors()) func otherFrames(_ selector: String) throws {
    let scene = try GallerySamples.scene(selector, appearance: GalleryStyles.appearance(.standard), options: ChartOptions(redundancyKeys: true))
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
    let before = try ChartExport.png(ChartExport.image(scene, size: size))
    let renderer = ImageRenderer(content: ChartView(scene, selection: .constant(1)).frame(width: 480, height: 270))
    renderer.isOpaque = true
    #expect(try ChartExport.png(#require(renderer.cgImage)) != before)
    #expect(try ChartExport.png(ChartExport.image(scene, size: size)) == before)

    let items = scene.plan.items
    #expect(ChartSelection.step(items, nil, by: 1) == items.first?.id)
    #expect(ChartSelection.step(items, nil, by: -1) == items.last?.id)
    #expect(ChartSelection.step(items, items[0].id, by: 1) == items[1].id)
    #expect(ChartSelection.step(items, items.last?.id, by: 1) == items.last?.id)
    #expect(ChartSelection.step([], nil, by: 1) == nil)

    // A click on an item's own position selects that item.
    let frame = try #require(scene.log.panels[0]).plotFrame
    let t = PlotTransform(panel: scene.plan.panels[0], frame: frame)
    for item in items { #expect(t.nearest(items, to: try #require(t.point(item.x, item.y)))?.id == item.id) }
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
    keys.append(try ChartScene(plan: plan, appearance: standard, options: ChartOptions(redundancyKeys: true)).renderKey(size: size, output: "pdf"))
    var request = try ChartRequest.example(columns)
    request.parameters = ["grid": .bool(false)]
    keys.append(try ChartScene(plan: ChartPlan(request), appearance: standard).renderKey(size: size, output: "pdf"))
    #expect(Set(keys).count == keys.count)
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
@MainActor @Test func hostedAccessibilityTree() throws {
    let scene = try GallerySamples.scene(columns, appearance: GalleryStyles.appearance(.standard))
    let host = NSHostingView(rootView: ChartView(scene, selection: .constant(nil)).frame(width: 480, height: 270))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 270), styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    var texts: [String] = []
    func visit(_ element: Any, _ depth: Int) {
        guard depth < 12, let node = element as? any NSAccessibilityProtocol else { return }
        texts += [node.accessibilityLabel(), node.accessibilityValue() as? String].compactMap(\.self)
        for child in node.accessibilityChildren() ?? [] { visit(child, depth + 1) }
    }
    visit(host, 0)
    #expect(texts.contains(scene.plan.summary), "\(texts)")
    for item in scene.plan.items { #expect(texts.contains(item.label), "\(texts)") }
}
#endif
