// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsSwiftUI
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

public enum ChartExportError: Error, Equatable { case invalidFrame, invalidScale, missingContext, noPage }

/// Static output of the same view that the app shows, without selection.
/// The caller supplies the physical frame in points. Source pixels are never interpreted here.
@MainActor
public enum ChartExport {
    public static let largestSide = 8192.0

    /// One PDF page of exactly `size`.
    public static func pdf(_ scene: ChartScene, size: CGSize) throws -> Data {
        try check(size)
        let bytes = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        let info: [CFString: Any] = [kCGPDFContextTitle: scene.plan.selector, kCGPDFContextSubject: scene.plan.summary]
        guard let consumer = CGDataConsumer(data: bytes as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary) else { throw ChartExportError.missingContext }
        var drewPage = false
        renderer(scene, size).render { _, draw in
            context.beginPDFPage(nil)
            draw(context)
            context.endPDFPage()
            drewPage = true
        }
        context.closePDF()
        guard drewPage, bytes.length > 0 else { throw ChartExportError.noPage }
        return bytes as Data
    }

    /// `scale` pixels per point.
    public static func image(_ scene: ChartScene, size: CGSize, scale: Double = 1) throws -> CGImage {
        try check(size)
        guard scale.isFinite, scale > 0, max(size.width, size.height) * scale <= largestSide else { throw ChartExportError.invalidScale }
        let renderer = renderer(scene, size)
        renderer.scale = scale
        renderer.isOpaque = true
        guard let image = renderer.cgImage else { throw ChartExportError.noPage }
        return image
    }

    public static func png(_ image: CGImage) throws -> Data {
        let bytes = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(bytes as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            throw ChartExportError.missingContext
        }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { throw ChartExportError.noPage }
        return bytes as Data
    }

    private static func check(_ size: CGSize) throws {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
              size.width <= largestSide, size.height <= largestSide else { throw ChartExportError.invalidFrame }
    }

    /// SwiftUI rounds positions to the pixels of the display that the process sees. An export must not depend on that display,
    /// so every layout is rounded to half points, whatever the output scale.
    private static let layoutScale = 2.0

    private static func renderer(_ scene: ChartScene, _ size: CGSize) -> ImageRenderer<some View> {
        ImageRenderer(content: ChartView(scene).frame(width: size.width, height: size.height).environment(\.displayScale, layoutScale))
    }
}
