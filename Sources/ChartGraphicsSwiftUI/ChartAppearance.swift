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
        func file(_ id: String) throws -> URL? {
            try catalog.runtimeFamilies.flatMap(\.faces).first { $0.faceID.rawValue == id }.map { try catalog.url(of: $0) }
        }
        let bindings = try theme.profile.fontBindings()
        if let name = theme.fontFamily?.lowercased(),
           let entry = catalog.entries.first(where: { $0.displayName.lowercased() == name || $0.familyID.rawValue == name }) {
            var own = bindings
            for role in own.bindings.keys { own.bindings[role]?.query = .familyID(entry.familyID.rawValue) }
            // A family without the weights of the profile, or in a pack that is not linked, leaves the fonts of the profile.
            if let made = try? Self(theme: theme, bindings: own, file: file) {
                self = made
                return
            }
        }
        try self.init(theme: theme, bindings: bindings, file: file)
    }

    /// `file` finds the file of a face, or nothing when its pack is not installed. Tests leave faces out.
    init(theme: ChartTheme, bindings: FontBindings, file: (String) throws -> URL?) throws {
        let profile = theme.profile
        let rich = try profile.resolver().resolve(context: theme.context.modifiers)
        let runs = try rich.resolveTypography(
            roles: theme.bindings.typographyRoles,
            bindings: bindings, resolver: FaceResolver.bundled()
        )
        // Every role is verified. Roles that share a face share its bytes. A variable face counts once per instance.
        var files: [String: CTFont] = [:]
        var faces: [TextRole: Face] = [:]
        for role in TextRole.allCases {
            let path = ChartTheme.typographyPath(role)
            guard let run = runs.first(where: { $0.role == path }) else { throw ChartThemeError.invalidRole(path.description) }
            let face = run.face
            let key = "\(face.sha256)#\(face.faceIndex)" + face.variation.map { "/\($0.tag)=\($0.value)" }.joined()
            if files[key] == nil {
                guard let url = try file(face.faceID) else { throw ChartThemeError.unverifiedFace(path.description) }
                let descriptor = try Self.descriptor(Data(contentsOf: url), url: url, sha256: face.sha256, index: Int(face.faceIndex), role: path.description)
                let font = Self.fonts[key] ?? CTFontCreateWithFontDescriptor(Self.instance(of: descriptor, at: face.variation), CGFloat(run.sizePoints), nil)
                Self.fonts[key] = font
                files[key] = font
            }
            guard let first = files[key] else { throw ChartThemeError.unverifiedFace(path.description) }
            let native = CTFontCreateCopyWithAttributes(first, CGFloat(run.sizePoints), nil, nil)
            // Core Text makes up the name of an instance, so a variable face is checked by its coordinates instead.
            let isExpected = face.variation.isEmpty
                ? CTFontCopyPostScriptName(native) as String == face.postScriptName
                : Self.coordinates(of: native, for: face.variation) == face.variation
            guard isExpected else { throw ChartThemeError.unverifiedFace(path.description) }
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

    /// The instance of a variable face, with every axis set. A static face stays as it is.
    /// The optical size is fixed too, because Core Text would otherwise change it with the size of the text.
    /// Contextual alternates are off. Inter would put a raised form of − + - – : ( ) next to digits and capitals. That form has
    /// only a private code, so a PDF would lose the sign: −8 would be copied, searched and read aloud as 8.
    private static func instance(of descriptor: CTFontDescriptor, at variation: [FontAxisValue]) -> CTFontDescriptor {
        guard !variation.isEmpty else { return descriptor }
        let coordinates = Dictionary(uniqueKeysWithValues: variation.map { (axisNumber($0.tag), NSNumber(value: $0.value)) })
        let opticalSize: Any = variation.first { $0.tag == "opsz" }.map { NSNumber(value: $0.value) } ?? ("none" as NSString)
        return CTFontDescriptorCreateCopyWithAttributes(descriptor, [
            kCTFontVariationAttribute: coordinates as NSDictionary,
            kCTFontOpticalSizeAttribute: opticalSize,
            kCTFontFeatureSettingsAttribute: [[kCTFontOpenTypeFeatureTag: "calt", kCTFontOpenTypeFeatureValue: 0] as NSDictionary] as NSArray,
        ] as CFDictionary)
    }

    /// Where the font really stands on the axes of `variation`. Core Text leaves out an axis at its default.
    static func coordinates(of font: CTFont, for variation: [FontAxisValue]) -> [FontAxisValue] {
        let applied = (CTFontCopyVariation(font) as NSDictionary?) as? [NSNumber: NSNumber] ?? [:]
        let axes = (CTFontCopyVariationAxes(font) as NSArray?) as? [[String: Any]] ?? []
        return variation.compactMap { axis in
            let number = axisNumber(axis.tag)
            let standard = axes.first { $0[kCTFontVariationAxisIdentifierKey as String] as? NSNumber == number }?[kCTFontVariationAxisDefaultValueKey as String] as? NSNumber
            return (applied[number] ?? standard).map { FontAxisValue(axis.tag, $0.doubleValue) }
        }
    }

    /// The four letters of an axis as the number that Core Text uses for it.
    private static func axisNumber(_ tag: String) -> NSNumber {
        NSNumber(value: tag.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
    }

    func face(_ role: TextRole) -> Face {
        guard let face = faces[role] else { preconditionFailure("init resolves every role") }
        return face
    }

    /// `scale` makes the text smaller where rows are closer than its lines.
    func text(_ string: String, _ role: TextRole, _ color: SwiftUI.Color, scale: Double = 1) -> some View {
        let face = face(role), font = scale == 1 ? face.font : CTFontCreateCopyWithAttributes(face.font, CTFontGetSize(face.font) * scale, nil, nil)
        return Text(verbatim: string).font(SwiftUI.Font(font)).tracking(face.tracking).lineSpacing(face.lineSpacing).foregroundStyle(color)
    }
}

extension SwiftUI.Color {
    init(chartRGB value: ChartRGB) {
        self.init(.sRGB, red: value.red, green: value.green, blue: value.blue, opacity: value.alpha)
    }
}
