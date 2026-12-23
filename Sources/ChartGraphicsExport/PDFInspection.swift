// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import PDFKit

/// What a chart PDF really contains: pages, embedded fonts, readable text and any raster images.
public struct PDFInspection: Hashable, Sendable, Codable {
    public struct Font: Hashable, Sendable, Codable {
        public var name: String
        public var embedded: Bool
        /// Length of the embedded font program. Zero when the file only names the font.
        public var programBytes: Int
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
    /// The text of the first page as a reader extracts it. Text drawn as outlines or pixels is missing here.
    public private(set) var text = ""

    public init(_ data: Data) throws {
        guard let provider = CGDataProvider(data: data as CFData), let document = CGPDFDocument(provider),
              let page = document.page(at: 1), let dictionary = page.dictionary else { throw ChartExportError.noPage }
        let box = page.getBoxRect(.mediaBox)
        (pages, width, height) = (document.numberOfPages, Double(box.width), Double(box.height))
        var resources: CGPDFDictionaryRef?
        if CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources), let resources { visit(resources, depth: 0) }
        fonts = Array(Set(fonts)).sorted { $0.name < $1.name }
        text = PDFDocument(data: data)?.page(at: 0)?.string ?? ""
    }

    private mutating func visit(_ resources: CGPDFDictionaryRef, depth: Int) {
        guard depth < 12 else { return }
        for font in Self.members(resources, "Font") {
            var value: CGPDFDictionaryRef?
            guard CGPDFObjectGetValue(font, .dictionary, &value), let value else { continue }
            // A Type 3 font holds drawings instead of a font program, so its glyphs cannot be traced to a face.
            let bytes = Self.programBytes(value)
            fonts.append(Font(name: Self.name(value, "BaseFont") ?? "?", embedded: bytes > 0, programBytes: bytes))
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

    private static func programBytes(_ font: CGPDFDictionaryRef) -> Int {
        var carrier = font
        var descendants: CGPDFArrayRef?
        var first: CGPDFDictionaryRef?
        if CGPDFDictionaryGetArray(font, "DescendantFonts", &descendants), let descendants,
           CGPDFArrayGetDictionary(descendants, 0, &first), let first { carrier = first }
        var descriptor: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(carrier, "FontDescriptor", &descriptor), let descriptor else { return 0 }
        for key in ["FontFile", "FontFile2", "FontFile3"] {
            var stream: CGPDFStreamRef?, format = CGPDFDataFormat.raw
            if CGPDFDictionaryGetStream(descriptor, key, &stream), let stream, let data = CGPDFStreamCopyData(stream, &format) { return CFDataGetLength(data) }
        }
        return 0
    }
}
