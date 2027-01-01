// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import DiagramKit
import Foundation

extension ScenePicture {
    /// The pictures that a request carries in `context.pictures`, by name, for ``DiagramScene/init(_:theme:typefaces:size:options:pictures:)``.
    /// They stay as they are, so PNG and JPEG work on every platform and WebP does not.
    public static func pictures(in request: ChartRequest) throws -> [String: ScenePicture] {
        var out: [String: ScenePicture] = [:]
        for (i, entry) in (request.context["pictures"]?.arrayValue ?? []).enumerated() {
            guard let name = entry["picture"]?.stringValue, let text = entry["image"]?.stringValue else { throw ChartIssue(.schema, "a picture has a name and an image", path: "/context/pictures/\(i)") }
            let parts = text.split(separator: ",", maxSplits: 1), bytes = parts.count == 2 ? Data(base64Encoded: String(parts[1])).map(Array.init) : nil
            let picture: ScenePicture? = switch parts.first {
            case "data:image/png;base64": .init(png: bytes)
            case "data:image/jpeg;base64": .init(jpeg: bytes)
            default: nil
            }
            guard let picture, picture.pixelSize != nil else { throw ChartIssue(.reference, "a picture is a PNG or JPEG file in base64", path: "/context/pictures/\(i)/image", identity: name) }
            out[name] = picture
        }
        return out
    }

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
