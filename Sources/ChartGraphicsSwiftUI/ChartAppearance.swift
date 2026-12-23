// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsStyles
import ColorKit
import CoreText
import DesignTokens
import DocumentStyleTokens
import Fonts
import Foundation
import SwiftUI
import Typography

/// Resolve once before constructing a view. Keep the provider's evidence for export checks.
@MainActor
public struct ChartAppearance {
    public let theme: ChartTheme
    public let runs: [ResolvedTypography]
    let axisFont: SwiftUI.Font
    let fill: SwiftUI.Color
    let label: SwiftUI.Color
    let stroke: SwiftUI.Color
    let background: SwiftUI.Color

    public init(theme: ChartTheme) throws {
        let profile = theme.profile
        let rich = try profile.resolver().resolve(context: theme.context.modifiers)
        let runs = try rich.resolveTypography(
            roles: theme.bindings.typographyRoles,
            bindings: profile.fontBindings(), resolver: FaceResolver.bundled()
        )
        guard let labelPath = theme.bindings.roleBindings["label"],
              let axis = runs.first(where: { $0.role == labelPath }) else {
            throw ChartThemeError.invalidRole("label")
        }
        let catalog = try FontCatalog.bundled()
        let face = axis.face
        guard let descriptor = catalog.runtimeFamilies.flatMap(\.faces).first(where: {
            $0.faceID.rawValue == face.faceID
        }) else { throw ChartThemeError.unverifiedFace(axis.role.description) }
        let url = try catalog.url(of: descriptor)
        let bytes = try Data(contentsOf: url)
        guard ResourceDigest.sha256(bytes) == face.sha256,
              let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              descriptors.indices.contains(face.faceIndex) else {
            throw ChartThemeError.unverifiedFace(axis.role.description)
        }
        let native = CTFontCreateWithFontDescriptor(descriptors[face.faceIndex], CGFloat(axis.sizePoints), nil)
        guard CTFontCopyPostScriptName(native) as String == face.postScriptName else {
            throw ChartThemeError.unverifiedFace(axis.role.description)
        }
        self.theme = theme
        self.runs = runs
        self.axisFont = SwiftUI.Font(native)
        self.fill = SwiftUI.Color(chartRGB: theme.areaFill)
        self.label = SwiftUI.Color(chartRGB: theme.label)
        self.stroke = SwiftUI.Color(chartRGB: theme.stroke)
        self.background = SwiftUI.Color(chartRGB: theme.background)
    }
}

private extension SwiftUI.Color {
    init(chartRGB value: RGBColor) {
        self.init(.sRGB, red: value.red, green: value.green, blue: value.blue, opacity: value.alpha)
    }
}
