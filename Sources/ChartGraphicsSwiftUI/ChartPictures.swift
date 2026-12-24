// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import CoreGraphics
import Foundation
import ImageIO

/// The pictures that a request in the format of Swift-Diagram-Catalog carries in its context.
public enum ChartPictures {
    /// A small file can hold a picture that needs gigabytes of memory.
    static let largestSide = 4096
    private static let types = ["png": "public.png", "jpeg": "public.jpeg", "webp": "org.webmproject.webp"]

    /// Decodes every picture under its name, for `assets` of ``ChartScene``. Empty when the request carries none.
    /// Check the request with `ChartPlan` first. Nothing is loaded from a path or the network.
    public static func images(in request: ChartRequest) throws -> [String: CGImage] {
        var out: [String: CGImage] = [:]
        for (i, entry) in (request.context["pictures"]?.arrayValue ?? []).enumerated() {
            let path = "/context/pictures/\(i)/image"
            guard let name = entry["picture"]?.stringValue, let text = entry["image"]?.stringValue else {
                throw ChartIssue(.schema, "a picture has a name and an image", path: "/context/pictures/\(i)")
            }
            out[name] = try decode(text, path: path, name: name)
        }
        return out
    }

    private static func decode(_ text: String, path: String, name: String) throws -> CGImage {
        func issue(_ message: String) -> ChartIssue { ChartIssue(.reference, message, path: path, identity: name) }
        let parts = text.split(separator: ",", maxSplits: 1)
        guard parts.count == 2, parts[0].hasPrefix("data:image/"), parts[0].hasSuffix(";base64"),
              let type = types[String(parts[0].dropFirst(11).dropLast(7))], let bytes = Data(base64Encoded: String(parts[1])) else {
            throw issue("a picture is a PNG, JPEG or WebP file in base64")
        }
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil), CGImageSourceGetType(source) as String? == type,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            throw issue("the picture cannot be read")
        }
        guard max(width, height) <= largestSide else {
            throw ChartIssue(.limit, "the picture has \(width) by \(height) pixels; at most \(largestSide) are allowed on a side", path: path, identity: name)
        }
        // The thumbnail in full size stands upright, whatever the camera noted about its position.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw issue("the picture cannot be read") }
        return image
    }
}
