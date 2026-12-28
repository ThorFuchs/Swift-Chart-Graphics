// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

public enum ChartExportError: Error, Equatable {
    case invalidFrame, invalidScale, missingContext, noPage
    /// There is no SVG of this chart yet. The text says what is missing.
    case unsupportedSVG(String)
}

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

    /// The profiles that ``svg(_:size:)`` can write.
    public static var svgProfiles: Set<String> { ChartSVG.profiles }

    /// The same drawing as SVG, `size` in points. Every label is text in the family of the style, which the reader of the file
    /// needs to have. The file holds no pixels, no script and no reference to another file.
    ///
    /// Each bar and each change has an identifier made of its data keys, such as `bar-2024-Direct` and
    /// `change-2024-Direct-2025-Direct`. All characters other than letters and digits of ASCII are written as `_` and their hexadecimal bytes.
    /// - Throws: ``ChartExportError/unsupportedSVG(_:)`` for every other profile, and for parts of a chart that have no SVG yet.
    public static func svg(_ scene: ChartScene, size: CGSize) throws -> String {
        try check(size)
        // Swift Charts decides where the plot lies, and only a drawing tells.
        _ = try pdf(scene, size: size)
        do { return try scene.svg(size: size) } catch let gap as ChartSVG.Unsupported { throw ChartExportError.unsupportedSVG(gap.reason) }
    }

    /// `scale` pixels per point.
    public static func image(_ scene: ChartScene, size: CGSize, scale: Double = 1) throws -> CGImage {
        try check(size)
        guard scale.isFinite, scale > 0, max(size.width, size.height) * scale <= largestSide else { throw ChartExportError.invalidScale }
        let renderer = renderer(scene, size)
        renderer.scale = scale
        renderer.isOpaque = true
        guard let image = renderer.cgImage else { throw ChartExportError.noPage }
        // Just after a simulator had started, the system returned images without any drawing and without an error.
        return try isUntouched(image) ? bitmap(scene, size: size, scale: scale) : image
    }

    /// The same picture drawn without the graphics processor.
    static func bitmap(_ scene: ChartScene, size: CGSize, scale: Double) throws -> CGImage {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int((size.width * scale).rounded()), height: Int((size.height * scale).rounded()), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw ChartExportError.missingContext }
        context.scaleBy(x: scale, y: scale)
        renderer(scene, size).render { _, draw in draw(context) }
        guard let image = context.makeImage() else { throw ChartExportError.noPage }
        return image
    }

    /// True when the corner is black. The background covers the whole page, so only a black style has this in a drawn image.
    static func isUntouched(_ image: CGImage) -> Bool {
        var pixel: [UInt8] = [0, 0, 0, 0]
        guard let corner = image.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1)), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return true }
        pixel.withUnsafeMutableBytes { buffer in
            CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return pixel[..<3].allSatisfy { $0 == 0 }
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

    private static func renderer(_ scene: ChartScene, _ size: CGSize) -> ImageRenderer<some View> {
        ImageRenderer(content: ChartView(scene).frame(width: size.width, height: size.height))
    }
}
