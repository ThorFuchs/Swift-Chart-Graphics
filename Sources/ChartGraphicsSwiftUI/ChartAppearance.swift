// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import CoreText
import DesignTokens
import DocumentStyleTokens
import Fonts
import Foundation
import SwiftUI
import Typography

/// The resolved style of one profile and context. Resolve it once and share it between charts.
@MainActor
public struct ChartAppearance {
    /// One verified face at its resolved size, with the metrics of its text role.
    struct Face {
        let font: CTFont
        let tracking: Double
        let lineHeight: Double

        func size(_ text: String) -> (width: Double, height: Double) {
            let run = NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTTrackingAttributeName as String): tracking,
            ])
            return (CTLineGetTypographicBounds(CTLineCreateWithAttributedString(run), nil, nil, nil), lineHeight)
        }
        /// Extra leading between wrapped lines.
        var lineSpacing: Double {
            max(0, lineHeight - Double(CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)))
        }
    }

    public let theme: ChartTheme
    /// Evidence of the face behind every typography role.
    public let runs: [ResolvedTypography]
    let faces: [TextRole: Face]

    /// One font object per verified face for all styles of the process. The system reuses the text of an earlier chart
    /// when the font is equal, even if it is another object. A PDF would then hold the same font twice.
    private static var fonts: [String: CTFont] = [:]

    public init(theme: ChartTheme) throws {
        let catalog = try FontCatalog.bundled()
        try self.init(theme: theme, bindings: theme.profile.fontBindings()) { id in
            try catalog.runtimeFamilies.flatMap(\.faces).first { $0.faceID.rawValue == id }.map { try catalog.url(of: $0) }
        }
    }

    /// `file` finds the file of a face, or nothing when its pack is not installed. Tests leave faces out.
    init(theme: ChartTheme, bindings: FontBindings, file: (String) throws -> URL?) throws {
        let profile = theme.profile
        let rich = try profile.resolver().resolve(context: theme.context.modifiers)
        let runs = try rich.resolveTypography(
            roles: theme.bindings.typographyRoles,
            bindings: bindings, resolver: FaceResolver.bundled()
        )
        // Every role is verified. Roles that share a face share its bytes.
        var files: [String: CTFont] = [:]
        var faces: [TextRole: Face] = [:]
        for role in TextRole.allCases {
            let path = ChartTheme.typographyPath(role)
            guard let run = runs.first(where: { $0.role == path }) else { throw ChartThemeError.invalidRole(path.description) }
            let face = run.face
            let key = (["\(face.sha256)#\(face.faceIndex)"] + face.variation.map { "\($0.tag)=\($0.value)" }).joined(separator: " ")
            if files[key] == nil {
                guard let url = try file(face.faceID) else { throw ChartThemeError.unverifiedFace(path.description) }
                let descriptor = try Self.descriptor(Data(contentsOf: url), url: url, sha256: face.sha256, index: Int(face.faceIndex), role: path.description)
                let font = try Self.fonts[key] ?? Self.instance(CTFontCreateWithFontDescriptor(descriptor, CGFloat(run.sizePoints), nil), at: face.variation, role: path.description)
                Self.fonts[key] = font
                files[key] = font
            }
            guard let first = files[key] else { throw ChartThemeError.unverifiedFace(path.description) }
            let native = CTFontCreateCopyWithAttributes(first, CGFloat(run.sizePoints), nil, nil)
            // The name of a variable face depends on its position, which `instance` has checked.
            guard !face.variation.isEmpty || CTFontCopyPostScriptName(native) as String == face.postScriptName else {
                throw ChartThemeError.unverifiedFace(path.description)
            }
            faces[role] = Face(font: native, tracking: run.letterSpacingPoints, lineHeight: run.lineHeightPoints)
        }
        self.theme = theme
        self.runs = runs
        self.faces = faces
    }

    /// The face in a font file, only if the bytes are the pinned ones.
    static func descriptor(_ bytes: Data, url: URL, sha256: String, index: Int, role: String) throws -> CTFontDescriptor {
        guard ResourceDigest.sha256(bytes) == sha256,
              let all = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              all.indices.contains(index) else { throw ChartThemeError.unverifiedFace(role) }
        return all[index]
    }

    /// A variable face at exactly the resolved position. Core Text lists the named instances of its file, and the first one
    /// can be another weight, so every axis is set and read back. A static face stays as it is.
    static func instance(_ font: CTFont, at position: [FontAxisValue], role: String) throws -> CTFont {
        guard !position.isEmpty else { return font }
        var wanted: [NSNumber: NSNumber] = [:]
        for axis in position { wanted[NSNumber(value: axis.tag.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) })] = NSNumber(value: axis.value) }
        let attributes = [kCTFontVariationAttribute: wanted as CFDictionary] as CFDictionary
        let result = CTFontCreateCopyWithAttributes(font, 0, nil, CTFontDescriptorCreateWithAttributes(attributes))
        // Core Text leaves an axis at its default out of the variation.
        let set = CTFontCopyVariation(result) as? [NSNumber: NSNumber] ?? [:]
        let axes = CTFontCopyVariationAxes(result) as? [[String: Any]] ?? []
        guard axes.count == wanted.count, axes.allSatisfy({ axis in
            guard let id = axis[kCTFontVariationAxisIdentifierKey as String] as? NSNumber, let value = wanted[id],
                  let actual = set[id] ?? axis[kCTFontVariationAxisDefaultValueKey as String] as? NSNumber else { return false }
            return abs(actual.doubleValue - value.doubleValue) < 0.001
        }) else { throw ChartThemeError.unverifiedFace(role) }
        return result
    }

    func face(_ role: TextRole) -> Face {
        guard let face = faces[role] else { preconditionFailure("init resolves every role") }
        return face
    }

    func text(_ string: String, _ role: TextRole, _ color: SwiftUI.Color) -> some View {
        let face = face(role)
        return Text(verbatim: string).font(SwiftUI.Font(face.font)).tracking(face.tracking).lineSpacing(face.lineSpacing).foregroundStyle(color)
    }
}

extension SwiftUI.Color {
    init(chartRGB value: ChartRGB) {
        self.init(.sRGB, red: value.red, green: value.green, blue: value.blue, opacity: value.alpha)
    }
}
