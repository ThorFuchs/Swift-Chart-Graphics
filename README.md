# Swift-Chart-Graphics

Native chart rendering with Swift Charts and SwiftUI, driven by Swift-Styles. Swift 6.4 · macOS 15+ · iOS 18+.

**Development scaffold.** One vertical column preview and 133 planned profiles. The 134 entries are implementation scope. No profile has passed production qualification yet.

[Implementation plan](Documentation/Plan.md) · [Architecture](Documentation/Architecture.md) · [Profile index](Documentation/Profiles.md) · [Codex handoff](Documentation/Codex.md)

## First chart

```swift
import ChartGraphicsCore
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import ChartGraphicsExport
import Foundation

@MainActor
func example() throws -> Data {
    let plan = try ColumnPlan(
        data: [.init(category: "North", value: 12), .init(category: "South", value: 18)],
        unit: "items", categoryOrder: ["North", "South"]
    )
    let theme = try ChartTheme(profile: .v1, context: .editorial)
    let view = CategoryColumns(plan: plan, appearance: try ChartAppearance(theme: theme))
    return try ChartPDF.render(view, size: CGSize(width: 480, height: 270))
}
```

Use the same view in a SwiftUI hierarchy. Run `swift test` on macOS and `python3 Scripts/check-catalog.py` to verify the offline inventory. The portable core and style targets also support non-Apple development. The pinned development profile needs a compatible Swift-Styles release before distribution.

The [contract packs](Contracts/README.md) include all inputs for work in this repository. No other checkout is required.
