# Changelog

## Unreleased

**Fixed:** when the task that read the diagram catalogue first was cancelled, every later chart failed with `missingCatalog` until the app started again. The next chart now reads the catalogue again.

## 0.11.0

**New:** the product `ChartGraphicsScene` turns a plan of any qualified profile into a `DiagramScene` of Swift-DiagramKit. The scene is drawn by `DiagramSceneView` on Apple platforms and written with `svg()` everywhere, without Swift Charts. Axes, names and numbers are placed by this package, so both show the same. Every mark, series, legend entry, change and line at a value has an ID made of its data keys. `ScenePicture.pictures(in:)` reads the pictures of `image-scatter` from the request, and a missing one throws `ChartSceneError.missingPicture`. `DiagramScene.chartRendererVersion` changes when a chart is laid out in another way. In the refined finish of the rounded profile, columns have the measures of Swift Charts on macOS 27, and values that a `ChartStyle` sets win. `ChartView` and `ChartExport` draw as before. The JSON of a plan names the row of an item, and its keys where it has several, so that a plan read back gives the same IDs. Older files are still read.

**New:** `ChartStyle.values` places the values of bars outside, inside at the end, in the middle, inside at the start, or nowhere (pieces of a stack get theirs in the middle, with the total at the end), and `ChartStyle.grid` chooses from no grid to a very fine one. The scene draws data tables as well, and then leaves out values and grid unless the style asks for them. Without room for the table it throws `ChartSceneError.dataTableNeeds` with the size that has it.

**New:** a request takes `interaction` with texts for the pointer: `{"hints": [{"at": {"category": "2025"}, "text": "New shop"}]}`. The last text that fits a mark counts, and an empty one shows nothing. So far the scene shows them. `ChartItem.hint` holds the text.

## 0.10.0

**Dependency:** colours and fonts come from Swift-Style-Engine 2.0, the new name of Swift-Styles. Imports and drawings stay the same. If another package still asks for Swift-Styles, that one has to be 1.3.0 or newer. Xcode needs to be 27 or newer while both names are in one project.

**New:** `ChartExport.svg(_:size:)` writes a chart as SVG, first for `keyed-measures/bar/grouped-column` with its change arrows, lines at a value and axis breaks. Labels stay text in the font family of the style, and bars and changes have identifiers made of their data keys. "Other" is grey there too, with its note. The file holds no pixels, scripts or references. `ChartExport.svgProfiles` lists the profiles; every other one throws `ChartExportError.unsupportedSVG`.

`Change.End.part` names the segment or series at the end of an arrow. The drawings are the same, so `ChartScene.rendererVersion` stays 6.

## 0.9.0

**New:** a request takes `others` for a member that stands for several small ones, such as "Other": `{"role": "category", "label": "Other", "entries": [{"name", "value"}]}`. The caller adds them up, and Swift-Diagram-Engine does so for its documents. This member is drawn last, also where the bars are ranked, and in a grey that takes no colour from the palette. 21 profiles take it, every other one refuses it.

**New:** `"note": true` in `others` writes the name and number of every entry below the drawing, the largest first. The note has at most three lines. What has no room is counted and added up at its end: "and 9 more (130)". `{"more": "und {count} weitere"}` has other words for that.

`ColorRole` has the new case `gathered` for this grey. A `switch` over all cases needs it.

Drawings without `others` stay the same, so `ChartScene.rendererVersion` is still 6.

## 0.8.1

**Changed:** a word that is too long for its line breaks where a syllable begins, "Donaudampfschifffahrts-gesellschaft" rather than "Donaudampfschifffahrtsg-esellschaft". Where that would cost a line that is not there, it breaks as before.

**Changed:** a name beside the plot takes three or four lines where its row has the room, before it ends in "…".

**Fixed:** beside horizontal bars with a data table the number of a bar with an axis break stood twice in its row.

`ChartScene.rendererVersion` is 6, so a store of drawings draws again.

## 0.8.0

**New:** a request takes `annotations`, arrows between two marks with the change from one to the other. The number always comes from the data: `percent`, `absolute`, `both` or `annualGrowth`. An arrow is `angled` or `straight`, and runs `above` the marks or from `middle` to middle. Columns, bars, stacks, groups, periods, waterfalls and lines take them, every other profile refuses them.

Between pieces of stacks an arrow runs through their middle, because over the stacks it would seem to compare the totals.

**New:** `annotations` also take lines across the plot, `{"kind": "valueLine", "at": "mean"}`. `at` is `mean`, `median` or a number, `label` a name such as "Target", and `of` picks one segment or series. The value axis reaches the line, its name keeps clear of numbers, and a line stops where it would strike a number through. A mean of the steps of a waterfall is refused.

**New:** the steps of a waterfall can have parts. Rows with the same `step` and a `part` each are stacked in the colour of the part, with the sum of the step above them. This needs Swift-Diagram-Catalog 1.6.

**New:** `valueBreak` leaves out a stretch of the value axis for an outlier, given with `from` and `to` or as `"auto"`. Every mark that goes through it carries the sign and its value, and both sides keep one scale. A break that hides the end of a mark, or zero, is refused. Without `valueBreak` an axis is never cut.

**New:** `dataTable` shows the numbers as a table that shares the places of the marks: below columns, lines and areas, beside horizontal bars, dots, intervals and funnels. `true` takes the numbers of the chart. `{"total": true}` adds the sum, and `"columns": [{"name", "values"}]` adds further columns with one value for every row of `data`. The table takes the place of the legend, of the names on that axis and of the numbers at the marks. 38 profiles take it, every other one refuses it. A table that does not fit is left out, and `ChartLayoutLog.sizeForTable` has the size that it needs.

**Changed look:** `ChartOptions` draws the refined finish without technical notes unless told otherwise. `ChartOptions(finish: .plain)` draws as before, with its notes and except for the corrected concentric rings, and `showsNotes: true` brings them back in the refined finish. `ChartScene.rendererVersion` is 5.

`ChartTheme(profile: .rounded, context:)` takes the scales made for that profile, with eight categories. `scales: .v1` gives the earlier ones.

- A gauge shows one large number with its unit below. The name stands in the gap of the arc.
- Symbols of an isotype row stand close together and have their amount behind them instead of an axis.
- A waffle has its shares beside the names, seats have their number there, and the fields of a Marimekko chart carry their shares when all of them fit.
- Names under a Marimekko chart stay upright. The share moves below a long name, and a narrow column has a number that a line below the plot explains (`FinishedPanel.footnote`).
- Dots in a count and proportion strip are as large as their cells allow. `Layer.Label.scale` is the size of a text relative to its role.
- Concentric rings have their names inside, or above the plot if one does not fit. A ranked bar sequence names its frame, radial bars their unit and a count and proportion strip its subset, even without notes (`ChartPlan.subject`).
- A number that is wider than its stage of a funnel stands beside it.

**New:** five profiles.

- `indexed-series/bar/combined-period-series` draws columns, lines and areas together, on one scale or two. Both scales have the same grid lines, and their zeros are at the same height.
- `multivariate-observations/scatter/grouped-area-bubble` colours bubbles by group.
- `keyed-measures/bar/pareto-column` sorts the columns, adds up their shares and highlights the causes that make up the reference share.
- `indexed-series/financial/price-with-volume` has the traded amounts in a strip below the prices, `high-low-close` shows prices without an opening.

`Panel.trailing` is a second value axis at the right. Its ticks are placed in units of the left axis.

**Fixed:** concentric rings reached under each other, because the inner radius of a sector is a part of its own outer radius. In a PDF, a transparent gradient was opaque. In the rounded profile a PDF lost the signs beside numbers as text, so −8 was copied and searched as 8. Inter's raised forms of these signs are no longer used, and the signs stand slightly lower. A name that breaks at its own hyphen no longer gets a second one.

## 0.7.0

The refined finish says more numbers at the marks, so the value axis can go, and refines series over time, distributions, scatter plots, grids, networks and hierarchies.

- Values stand at grouped, mirrored and stacked bars, at dots and lollipops, and at the columns of periods.
- Shares stand in the pieces of a bar only when all of them fit. Otherwise the axis stays.
- Of two overlapping bars the front one is solid. Dots are larger and have a guide line to their name.
- References, targets and chance lines are grey and dashed, so the measured line stands out.
- Rank charts have the names in the colour of their line beside the plot. Slope charts have the values beside the names instead of an axis, and names of close values move apart.
- A range between two bounds shows its bounds as lines. Lanes of a signal ridgeline have a pale area.
- Lines and the areas between them keep their legend. Before, all names stood at one end.
- Density curves have their names at their peaks, if there is room. Models, references and frames are grey.
- Dots of a stack touch each other. Estimates stand on a pale band instead of a thin line. Dots in scatter and strip plots adapt to their number unless a size is given.
- Outlines of radar charts, overlapping histograms and cumulative curves are solid. They keep their dashes with redundancy keys.
- Edges of networks and trees are pale, packed circles have no outlines, a bubble matrix has a guide line for every row, and aisles of a seat grid have no number.
- Text on the strongest colours of a scale is white, as on every other blue. Continuous fields have no seams and one flat colour for one value.
- Names under many arcs stand in up to three rows. Low panels have fewer numbers and smaller dots.
- Swift-Styles is accepted up to 2.0.0, so an app can move to Swift-Styles 1.0 with this package.

## 0.6.0

- `ChartTheme.styled(_:)` draws every chart in colours and a font of the host. `ChartStyle` holds background, text, lines, accent, palette and family. Scales for quantities, missing values and help lines are mixed from them. Without it every drawing is the same as before.
- `ChartStyle` also takes gradients and patterns for categories, corners, gaps, a light gradient and the width of lines. Marks whose colour stands for a number stay plain.

Four profiles have a second form, chosen by a parameter of Swift-Diagram-Catalog 1.3.0. Without it they draw as before.

- `grouped-column` with `orientation: horizontal` draws horizontal bars, the first category on top.
- `numeric-line` with `orientation: vertical` lets x run down.
- `overlapping-frequency-histogram` with `mark: lines` draws a line through the middles of the bins for each group.
- `temporal-period-column` with `mirrored: true` draws every column as far below zero as above it. It refuses values below zero.
- `chart-gallery examples` draws these forms too.
- The package needs Swift-Diagram-Catalog 1.3.0.

The text of a narrow funnel stage stands beside it. It was hard to read on the stage.

Charts have a second look, off by default.

- `ChartOptions.finish = .refined` draws the reviewed look: values at the bars where they fit, names at the ends of lines and beside areas, white text on blue, stronger lines, long names in several lines, and bars that are square at the zero line as in Swift Charts. `.plain` stays the default and draws as before.
- `ChartOptions.title` puts a title into the picture, and `showsNotes` shows or hides the technical notes below it.
- `ChartTheme(profile:context:scales:)` takes `scales: .rounded`: eight category colours and a blue scale. The package needs Swift-Styles 0.7.0.

## 0.5.0

- The package needs Swift-Diagram-Catalog 1.0.0. Seven profiles were merged into others, so 130 are left, and 12 have a new key. Earlier keys still work: they lead to the profile of today, and `ChartContract.forward(from:)` names it. The rows of a merged profile have to follow the contract of the profile that it became; the error says what has changed.
- Hierarchies, directed networks, seat maps, waffles, waterfalls, Marimekko charts, rank ribbons, arc networks and dendrograms are drawn from measured rows. The package calculates the positions. Requests with prepared positions still work.
- For 74 profiles a request may follow the contract or the earlier format. The earlier format will be removed later.
- A numeric line and an area leave a gap where a value is missing. A streamgraph can lie around the centre or follow the calmest baseline. Isotype symbols can stand for more than one unit.
- A treemap with two or three main branches has a colour for each.
- Requests in the format of the catalogue are drawn completely: the gauge marks the limits of its zones, the event timeline has its periods on the axis and a heading over every section, and up to 8 progress rings are accepted instead of 6.
- `ChartPictures.images(in:)` decodes the pictures that a request for `image-scatter` carries. Pass the result to `ChartScene` as `assets`.
- The gallery shows the examples of the contracts, and the small test data behind the reviewed pictures with a switch. `chart-gallery examples DIR` draws them all.
- A direct label takes the side where the fewest lines run through its text. The rank chart keeps room for long names, and a sunburst with four or more levels names more of its parts.
- The note about observations at the same place names their group.
- `ChartExport.image` notices when the system returns an image without any drawing, and draws it again. That happened once, just after a simulator had started. Before, the caller got a black image without an error.

## 0.4.0

- The input contracts come from [Swift-Diagram-Catalog](https://github.com/ThorFuchs/Swift-Diagram-Catalog) from 0.1.0 up to 1.0.0. The copies in this repository are gone. For 35 profiles the catalogue has other schemas than before; six of them have other fields. A request may follow the contract or the earlier format, so existing requests keep working. The earlier format will be removed later. [The contract page](Contracts/README.md) lists the differences.
- `ChartContract` gives the contract of the catalogue, with its own purpose and example, and is no longer `Decodable`. `ChartRequest.example(_:)` is still the request that the gallery draws. The summary of 34 profiles starts with the new purpose, and the table of five profiles has its columns in the order of the contract.

## 0.3.0

- The waterfall connects its bars with dashed lines at the running total.
- A second look: `ChartTheme(profile: .rounded, context:)` draws rounded marks, small gaps and a light gradient in Apple's blue, green and orange, with Inter. The values come from `diagram-rounded-v1` in Swift-Styles. Colours that stand for a number stay flat, and the ends of a mark stay on their values. An app that uses it links `FontPackSans` from Swift-Fonts. `diagram-v1` draws as before.
- Swift-Styles is accepted from 0.2.1 up to 1.0.0, because the rounded profile is new there. The evidence belongs to 0.2.1.
- The colours for quantities, missing values and help lines come from `ChartScaleProfile.v1` in Swift-Styles. Their values are the same. `ChartTheme.scales` replaces `muted`, `missing`, `sequentialPalette` and `divergingPalette`. `ChartThemeError.unsupportedStyle` replaces `invalidScale`.

## 0.2.0

- Swift-Styles is accepted from 0.1.1 up to 1.0.0, no longer in one exact version. On Apple platforms this also holds for Swift-Typography from 0.3.2 and Swift-Fonts from 0.3.1. An app can now use this package together with others that need a newer version. The evidence still belongs to Swift-Styles 0.1.1.
- `ChartView(_:selection:viewport:)` zooms and moves the visible part of the plots, with two fingers, by dragging, with the keys `+`, `-` and `0`, and with VoiceOver. Marks, shapes and labels are cut at the edge of the plot. The plan and every export stay the same.
- The grid choropleth and the tile grid map take an optional context field `regions`. A region that is missing or not declared is then an error.
- `ChartPlan.numberFormat` says how the numbers of a plan are written. The audio graph uses it too.
- `chart-gallery measure FILE` measures time and memory of large inputs.
- Three new profiles: a sunburst (`trees/hierarchy-layout/radial-hierarchy`), a gauge (`keyed-measures/gauge/bounded-value-gauge`) and progress rings (`keyed-measures/gauge/concentric-progress-rings`). That makes 137.

## 0.1.0

The first version. It needs Swift 6.4, macOS 15 or iOS 18; the core and the styles also run on Linux.

- `ChartGraphicsCore`: 134 chart profiles with checked input contracts, plans and layout.
- `ChartGraphicsStyles`: colours and scales of `diagram-v1` from Swift-Styles 0.1.1, in the contexts standard, editorial and midnight.
- `ChartGraphicsSwiftUI`: `ChartView` with exact fonts, selection and accessibility, and `ChartTableView`.
- `ChartGraphicsExport`: PDF and images with the same drawing as on screen.
- `ChartGraphicsGallery`: every profile in one offline gallery.

Known limits:

- The pictures were reviewed by Claude and by automatic checks, not by a person.
- Nobody has listened to the charts with VoiceOver, and nothing was tested on a real device. macOS 15 and iOS 18 are only checked by the compiler.
- At most three categories by colour.
- Swift-Styles is required in exactly version 0.1.1. An app that needs another version of it cannot use this package.
- Still open: [CG02](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/2), [CG10](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/10), [CG11](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/11), [CG13](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/13), [CG14](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/14) and [CG16](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/18).

[All limits](https://github.com/ThorFuchs/Swift-Chart-Graphics/blob/0.1.0/Documentation/Limits.md). Before 1.0 a minor version may change the API, so depend on it with `.upToNextMinor(from: "0.1.0")`.
