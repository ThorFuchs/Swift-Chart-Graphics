// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import DiagramKit

public enum ChartSceneError: Error, Equatable {
    /// The shared scene can't show this chart yet. The text says what is missing.
    case unsupported(String)
    case invalidSize
    /// The plan names a picture that the caller did not give.
    case missingPicture(String)
    /// The data table has no room. This size has it.
    case dataTableNeeds(SceneSize)
}

/// How a chart is laid out in a scene.
public struct ChartSceneOptions: Hashable, Sendable {
    public var finish: ChartFinish
    /// Written over the drawing. `nil` leaves the title to the document around it.
    public var title: String?
    /// Units, methods and definitions below the drawing.
    public var showsNotes: Bool
    /// Letters inside the marks, for readers who don't tell the colours apart.
    public var redundancyKeys: Bool

    public init(finish: ChartFinish = .refined, title: String? = nil, showsNotes: Bool = false, redundancyKeys: Bool = false) {
        (self.finish, self.title, self.showsNotes, self.redundancyKeys) = (finish, title, showsNotes, redundancyKeys)
    }
}

extension DiagramScene {
    /// Changes when the same chart is laid out or drawn in another way, so that a store of drawings draws again. Numbers up to 6
    /// belong to `ChartScene.rendererVersion`, the drawing with Swift Charts.
    public static let chartRendererVersion = "7"

    /// The charts that ``init(_:theme:typefaces:size:options:pictures:)`` can lay out.
    public static var chartProfiles: Set<String> {
        get throws { Set(try ChartProfile.catalog().filter { $0.state == .qualified }.map(\.id)) }
    }

    /// A chart as the shared scene, without Swift Charts and on every platform. `size` is in points.
    ///
    /// Marks, entries of the legend, change arrows and lines at a value become elements. The IDs of marks and arrows are made of the
    /// data, such as `mark` with `2025` and `Direct`. A mark also takes the pointer in the empty part of its column. The texts for the
    /// pointer come from ``ChartRequest/interaction``.
    ///
    /// - Parameter pictures: The pictures that ``ChartPlan/assets`` names. Nothing is loaded from a path or the network.
    public init(_ plan: ChartPlan, theme: ChartTheme, typefaces: ChartTypefaces, size: SceneSize, options: ChartSceneOptions = .init(), pictures: [String: ScenePicture] = [:]) throws {
        if let name = plan.assets.sorted().first(where: { pictures[$0] == nil }) { throw ChartSceneError.missingPicture(name) }
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { throw ChartSceneError.invalidSize }
        var options = options
        (options.finish.values, options.finish.grid) = (theme.host?.values, theme.host?.grid)
        // The letters stand in the middle of the marks.
        if options.redundancyKeys, options.finish.values != nil, options.finish.values != .hidden { options.finish.values = .outsideEnd }
        var painter = ChartScenePainter(plan: plan, theme: theme, colors: try ChartColors(plan, theme: theme, finish: options.finish), typefaces: typefaces, options: options, pictures: pictures)
        try painter.draw(size)
        self.init(size: size, background: painter.colors.color(.background), title: options.title ?? "", summary: plan.summary,
                  nodes: painter.nodes, elements: painter.elements, resources: .init(fonts: painter.fonts, tiles: painter.colors.tiles, pictures: pictures.filter { plan.assets.contains($0.key) }))
    }
}
