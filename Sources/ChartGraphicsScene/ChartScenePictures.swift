// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import DiagramKit
import Foundation
#if canImport(ImageIO)
import ImageIO
#endif

extension ScenePicture {
    /// The pictures that a request carries in `context.pictures`, by name, for ``DiagramScene/init(_:theme:typefaces:size:options:pictures:)``.
    /// A PNG and an upright JPEG stay as they are. Apple platforms also take WebP and turn a JPEG that its camera noted as lying.
    /// A picture has at most 4096 pixels on a side, because a small file can hold one that needs gigabytes of memory.
    public static func pictures(in request: ChartRequest) throws -> [String: ScenePicture] {
        var out: [String: ScenePicture] = [:]
        for (i, entry) in (request.context["pictures"]?.arrayValue ?? []).enumerated() {
            guard let name = entry["picture"]?.stringValue, let text = entry["image"]?.stringValue else { throw ChartIssue(.schema, "a picture has a name and an image", path: "/context/pictures/\(i)") }
            let parts = text.split(separator: ",", maxSplits: 1), bytes = parts.count == 2 ? Data(base64Encoded: String(parts[1])).map(Array.init) : nil
            let picture: ScenePicture? = switch parts.first {
            case "data:image/png;base64": .init(png: bytes)
            case "data:image/jpeg;base64": .init(jpeg: bytes)
            case "data:image/webp;base64": .init(png: bytes)
            default: nil
            }
            let path = "/context/pictures/\(i)/image"
            func tooLarge(_ width: Int, _ height: Int) -> ChartIssue? {
                max(width, height) <= 4096 ? nil : ChartIssue(.limit, "the picture has \(width) by \(height) pixels; at most 4096 are allowed on a side", path: path, identity: name)
            }
            #if canImport(ImageIO)
            if let bytes, picture != nil, let made = try upright(bytes, isWebP: parts.first == "data:image/webp;base64", tooLarge: tooLarge) {
                out[name] = made
                continue
            }
            #endif
            guard let picture, let size = picture.pixelSize else { throw ChartIssue(.reference, "a picture is a PNG or JPEG file in base64, or WebP on Apple platforms", path: path, identity: name) }
            if let issue = tooLarge(Int(size.width), Int(size.height)) { throw issue }
            out[name] = picture
        }
        return out
    }

    #if canImport(ImageIO)
    /// A PNG of a WebP file or of a picture that lies on its side. Nil for every other file, which can stay as it is.
    private static func upright(_ bytes: [UInt8], isWebP: Bool, tooLarge: (Int, Int) -> ChartIssue?) throws -> ScenePicture? {
        guard let source = CGImageSourceCreateWithData(Data(bytes) as CFData, nil), (CGImageSourceGetType(source) as String? == "org.webmproject.webp") == isWebP,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              isWebP || (properties[kCGImagePropertyOrientation] as? Int ?? 1) != 1 else { return nil }
        if let issue = tooLarge(width, height) { throw issue }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: max(width, height),
        ]
        let data = NSMutableData()
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary), let file = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(file, image, nil)
        return CGImageDestinationFinalize(file) ? .init(png: [UInt8](data as Data)) : nil
    }
    #endif

    /// The size in the head of the file, or nil for a drawing and for a file that is none.
    var pixelSize: SceneSize? {
        func number(_ bytes: [UInt8], _ at: Int, _ count: Int) -> Int { bytes[at..<at + count].reduce(0) { $0 << 8 | Int($1) } }
        func size(_ width: Int, _ height: Int) -> SceneSize? { width > 0 && height > 0 ? .init(width: Double(width), height: Double(height)) : nil }
        if let png { return png.count >= 24 && png.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) ? size(number(png, 16, 4), number(png, 20, 4)) : nil }
        guard let jpeg, jpeg.starts(with: [0xFF, 0xD8]) else { return nil }
        var at = 2
        while at + 9 < jpeg.count, jpeg[at] == 0xFF {
            // The frame header has the size. 0xC4, 0xC8 and 0xCC are other tables.
            if case 0xC0...0xCF = jpeg[at + 1], ![0xC4, 0xC8, 0xCC].contains(jpeg[at + 1]) { return size(number(jpeg, at + 7, 2), number(jpeg, at + 5, 2)) }
            at += 2 + number(jpeg, at + 2, 2)
        }
        return nil
    }
}
