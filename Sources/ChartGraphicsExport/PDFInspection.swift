// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation

/// What a chart PDF really contains: pages, embedded fonts and any raster images.
public struct PDFInspection: Hashable, Sendable, Codable {
    public struct Font: Hashable, Sendable, Codable {
        public var name: String
        public var embedded: Bool
    }
    public struct Raster: Hashable, Sendable, Codable {
        public var width: Int
        public var height: Int
    }
    public private(set) var pages: Int
    public private(set) var width: Double
    public private(set) var height: Double
    public private(set) var fonts: [Font] = []
    public private(set) var rasters: [Raster] = []

    public init(_ data: Data) throws {
        guard let provider = CGDataProvider(data: data as CFData), let document = CGPDFDocument(provider),
              let page = document.page(at: 1), let dictionary = page.dictionary else { throw ChartExportError.noPage }
        let box = page.getBoxRect(.mediaBox)
        (pages, width, height) = (document.numberOfPages, Double(box.width), Double(box.height))
        var resources: CGPDFDictionaryRef?
        if CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources), let resources { visit(resources, depth: 0) }
        fonts = Array(Set(fonts)).sorted { $0.name < $1.name }
    }

    private mutating func visit(_ resources: CGPDFDictionaryRef, depth: Int) {
        guard depth < 12 else { return }
        for font in Self.members(resources, "Font") {
            var value: CGPDFDictionaryRef?
            guard CGPDFObjectGetValue(font, .dictionary, &value), let value else { continue }
            fonts.append(Font(name: Self.name(value, "BaseFont") ?? "?", embedded: Self.embedded(value)))
        }
        for object in Self.members(resources, "XObject") {
            var stream: CGPDFStreamRef?
            guard CGPDFObjectGetValue(object, .stream, &stream), let stream, let info = CGPDFStreamGetDictionary(stream) else { continue }
            if Self.name(info, "Subtype") == "Image" {
                var w: CGPDFInteger = 0, h: CGPDFInteger = 0
                CGPDFDictionaryGetInteger(info, "Width", &w)
                CGPDFDictionaryGetInteger(info, "Height", &h)
                rasters.append(Raster(width: w, height: h))
            }
            var inner: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(info, "Resources", &inner), let inner { visit(inner, depth: depth + 1) }
        }
    }

    private static func members(_ dictionary: CGPDFDictionaryRef, _ key: String) -> [CGPDFObjectRef] {
        var group: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(dictionary, key, &group), let group else { return [] }
        var out: [CGPDFObjectRef] = []
        CGPDFDictionaryApplyBlock(group, { _, object, _ in out.append(object); return true }, nil)
        return out
    }

    private static func name(_ dictionary: CGPDFDictionaryRef, _ key: String) -> String? {
        var value: UnsafePointer<CChar>?
        guard CGPDFDictionaryGetName(dictionary, key, &value), let value else { return nil }
        return String(cString: value)
    }

    private static func embedded(_ font: CGPDFDictionaryRef) -> Bool {
        if name(font, "Subtype") == "Type3" { return true }
        var carrier = font
        var descendants: CGPDFArrayRef?
        var first: CGPDFDictionaryRef?
        if CGPDFDictionaryGetArray(font, "DescendantFonts", &descendants), let descendants,
           CGPDFArrayGetDictionary(descendants, 0, &first), let first { carrier = first }
        var descriptor: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(carrier, "FontDescriptor", &descriptor), let descriptor else { return false }
        return ["FontFile", "FontFile2", "FontFile3"].contains { key in
            var stream: CGPDFStreamRef?
            return CGPDFDictionaryGetStream(descriptor, key, &stream)
        }
    }
}
