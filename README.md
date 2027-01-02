# Swift-Chart-Graphics

Native charts for prepared data, drawn with Swift Charts and SwiftUI and styled by Swift-Style-Engine. Swift 6.4 · macOS 15+ · iOS 18+.

The package draws 135 chart profiles. Each one has an input contract, checks its data, and gives the same drawing on screen and in a PDF. All of them are qualified by [automatic evidence](Documentation/Evidence.md), listed in the [report](Evidence/report.json). The pictures were reviewed by Claude, and a person approved most of them on an overview. Open points are listed in [Limits](Documentation/Limits.md).

[Architecture](Documentation/Architecture.md) · [Profile index](Documentation/Profiles.md) · [Evidence](Documentation/Evidence.md) · [Limits](Documentation/Limits.md) · [Performance](Documentation/Performance.md) · [Plan](Documentation/Plan.md) · [Contracts](Contracts/README.md)

## Installation

```swift
.package(url: "https://github.com/ThorFuchs/Swift-Chart-Graphics.git", from: "0.11.0")
```

It accepts Swift-Style-Engine from 0.7.0 up to 2.0.0; the pictures were reviewed with 0.7.0. Changes are listed in the [changelog](CHANGELOG.md).

## First chart

```swift
import ChartGraphicsCore
import ChartGraphicsStyles
import ChartGraphicsSwiftUI
import SwiftUI

let request = ChartRequest(
    selector: "keyed-measures/bar/vertical-category-column",
    data: [["category": "North", "value": 12], ["category": "South", "value": 18]],
    context: ["unit": "items", "categoryOrder": ["North", "South"]]
)

@MainActor func chart() throws -> ChartView {
    let plan = try ChartPlan(request)
    let appearance = try ChartAppearance(theme: ChartTheme(profile: .v1, context: .editorial))
    return ChartView(try ChartScene(plan: plan, appearance: appearance))
}
```

`ChartRequest(json:)` reads the same request from JSON. `ChartView(scene, selection: $id)` adds selection by click, tap and arrow keys. `ChartTableView(plan)` shows the same data as a table.

```swift
import ChartGraphicsExport
let pdf = try ChartExport.pdf(scene, size: CGSize(width: 480, height: 270)) // points
```

`ChartExport.svg` writes the same drawing as SVG, so far for `keyed-measures/bar/grouped-column` only. `ChartExport.svgProfiles` lists what it accepts, and everything else throws `ChartExportError.unsupportedSVG` with the reason. Labels stay text in the font family of the style, which the reader of the file needs to have. Every bar and every change arrow has an identifier made of its data keys, such as `bar-2024-Direct` and `change-2024-Direct-2025-Direct`.

### Without Swift Charts

`ChartGraphicsScene` turns a plan into a `DiagramScene` of Swift-DiagramKit, on every platform. It draws every qualified profile; `DiagramScene.chartProfiles` lists them.

```swift
import ChartGraphicsScene
let scene = try DiagramScene(plan, theme: theme, typefaces: typefaces, size: .init(width: 480, height: 270))
let svg = scene.svg()                          // every platform
DiagramSceneView(scene, selection: $selected)  // DiagramKitUI, with texts at the pointer, selection and menus
```

In the refined finish of `diagram-rounded-v1`, columns have the measures of Swift Charts: corners of 2 points, half-point lines behind the marks, labels of 11 points, the gradient of `Color.gradient`, the legend below the plot and the numbers of a y axis on the right. Values stand above the columns where they fit, and then there is no axis. Every other chart shares the lines, labels, legend and axis, and its marks keep the corners and gaps of the style. `radius`, `lift`, `stroke` and `lineWidth` of a `ChartStyle` win over these measures.

A style says where values stand and how dense the grid is:

```swift
style.values = .insideEnd  // .outsideEnd, .insideEnd, .center, .insideStart or .hidden
style.grid = .fine         // .hidden, .coarse, .normal, .fine or .ultraFine
```

Columns and bars share these names: the end is the side away from zero. Without `values` and `grid`, values stand behind the ends where they all have room, and the axis with its grid replaces them where not. With a data table there is neither. A style can ask for several of them together. Numbers without room still give way to the axis. A bar that is too short for its number inside gets it outside. Where numbers are wider than their bars, all of them stand outside.

Every mark is an element with an ID made of its data keys. Lines and areas are elements as well, such as `series` with `Slate`, and lead to their points. `image-scatter` needs its pictures: `ScenePicture.pictures(in: request)` takes them from the request, and the host passes them as `pictures`.

`ChartTypefaces` takes the widths of the texts from the host, which measures them in the fonts that draw them. `Integration/Scene` shows this with Swift-Typography. A request gives its own texts for the pointer:

```json
"interaction": {"hints": [{"at": {"category": "2025", "segment": "Direct"}, "text": "New shop in May"}]}
```

`at` names fields of the data. The last text that fits a mark counts, and an empty one shows nothing. A mark without one shows its name and value.

### Errors and styles

Resolve one `ChartAppearance` per style context and share it. All errors come from the initialisers, before anything is drawn:

- `ChartIssue` names the rejected field, row and identity.
- `ChartThemeError` covers a missing style role, a changed font file, a missing image and more categories than the palette has colours.

A chart can have the colours and the font of its document. What you leave out stays with the profile or is mixed from the rest:

```swift
let style = ChartStyle(background: paper, label: ink, accent: brand, palette: [brand, second, third], fontFamily: "Lora")
let appearance = try ChartAppearance(theme: ChartTheme(profile: .rounded, context: .standard).styled(style))
```

The host links the font pack that holds the family. Text sizes stay with the profile.

A style can also fill its categories with gradients and patterns, and set corners, gaps and the width of lines:

```swift
style.fills = [.plain, .pattern("stripes.diagonal"), .gradient(stops: [.init(offset: 0, color: light), .init(offset: 1, color: dark)])]
style.radius = 3
```

The patterns are the tiles of Swift-Color. A mark whose colour stands for a number is always plain.

A chart is drawn in the refined finish: values and names stand at the marks where they fit, and replace the axis or the legend. `ChartOptions` chooses the rest:

```swift
ChartOptions(finish: .plain)                          // every axis, legend and note of the plan
ChartOptions(showsNotes: true, title: "Delivery times") // title and technical notes in the picture
```

`plan.diagnostics` tells what the reader should know about accepted data, for example missing or hidden values.

## Products

| Product | Content |
| --- | --- |
| ChartGraphicsCore | Contracts, validation, plans, layout. Runs on Linux too. |
| ChartGraphicsStyles | Colours, scales and shape of `diagram-v1` and `diagram-rounded-v1`. Runs on Linux too. |
| ChartGraphicsScene | Every chart as a `DiagramScene`, with its own axes. Runs on Linux too. |
| ChartGraphicsSwiftUI | `ChartView`, exact fonts, accessibility, table |
| ChartGraphicsExport | PDF and image export, PDF inspection |
| ChartGraphicsGallery | `GalleryView` with every profile, offline |

## Commands

```sh
swift run chart-gallery                 # the gallery on macOS
swift run chart-gallery render DIR      # every profile as PNG and PDF, with a report
swift run chart-gallery examples DIR    # the example of every contract, rounded and refined
swift test                              # portable tests on Linux, all tests on macOS
python3 Scripts/check-catalog.py        # registry and contracts
python3 Scripts/build-evidence.py verify # is the evidence still about these files?
python3 -m unittest discover -s Tests/Evidence
swift run --package-path Examples/Consumer
```

A change of a drawing needs new pictures in `Tests/Baselines`, also for the variants `*.macOS-27.0.png` of the CI machine. Draw them with `chart-gallery render`, look at them, copy them, enter their digests in `review.json`, and increase `ChartScene.rendererVersion`.
