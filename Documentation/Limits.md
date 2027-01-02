# Known limits

## Not verified

- **VoiceOver by ear.** Tests read the accessibility tree, the summaries, the items and the audio graph. Nobody has listened to VoiceOver or used the charts with a braille display.
- **Real devices and older systems.** The tests run on macOS and, with a local signature, in the iOS simulator. Nothing was installed on a device. The picture comparison and the accessibility tree are tested for every profile, on macOS only. The deployment floor of macOS 15 and iOS 18 is checked by the compiler only.
- **Colour vision.** Swift-Color marks its palettes as candidates without a colour vision review. Dashes, symbols and letters repeat the category, so colour is never the only sign.
- **A third look.** The contexts `standard` and `editorial` of `diagram-v1` have the same values, so their pictures are equal. Only `midnight` looks different.
- **Statistical fitness.** The package checks the form of prepared data. It cannot tell whether an estimate, density or interval was computed well.
- **Differences between systems.** In the test process on macOS 27.0.1, 17 profiles are drawn up to half a point away from their picture on 27.3. The gallery command draws the same on both. Content and order are equal. The cause is not known, a change in SwiftUI is likely. These profiles have a second baseline, `*.macOS-27.0.png`.

## By design

- The rounded look needs the pack `FontPackSans` in the app, about 18 MB. Without it `ChartAppearance` throws and names the pack. Its green and orange have a contrast of 2.2 and 2.3 on white, a decision documented in Swift-Style-Engine.
- The full evidence covers `diagram-v1` with the plain finish. In the default look, tests compare the PDF of every profile with its picture, and reviewed pictures of 15 profiles. The rounded look with the plain finish has reviewed pictures of nine.
- White text on the blue of the rounded profile has a contrast of 3.5 at the lower end of the gradient and 2.7 at the upper one. The rule in Swift-Style-Engine, white from 3 on, looks at the colour without its gradient.
- A gap takes at most a third of a small mark, so no mark disappears.
- Context texts about what the package itself calculates or draws accept only the wording that is true, for example `one row one observation` for a cumulative distribution. `Statements.swift` lists them. Texts about prepared data, such as an estimator, a rounding rule or an external layout, are shown as the caller wrote them. The package cannot check those.
- At most three categories by colour. More need a central extension in Swift-Style-Engine.
- At most 10 000 rows per chart, 2000 pictorial symbols, 64 child charts and 1000 rows or columns in a grid. Bar charts with thousands of names are slow, see [Performance](Performance.md).
- The table, the items and the axes show supplied numbers with every digit. Computed numbers that do not end, such as a third, have six significant digits and at least two decimals. Other drawn numbers are cut in the same way when they have more than twelve digits. From 10⁹ and below 10⁻⁴ numbers use scientific notation.
- Shares are spoken with one decimal and period lengths in days with three.
- At most 500 items as single accessibility elements. The table holds all rows.
- Text keeps the size of the style, 12 pt. It does not follow Dynamic Type. `ChartTableView` does.
- Quantitative colours stay the same on a dark background, so dark steps have little contrast to it.
- Direct labels are left out when they would overlap or do not fit. The layout log names them.
- Category names beside a plot take at most 35 % of the width and two lines. The layout log names those that may be shortened.
- Rings of a polar chart carry numbers only where no data lies. Otherwise the note lists their values.
- No layout of graphs or trees apart from the sectors of `radial-hierarchy`, whose angles follow from the weights, no routing, no map projection, no network access.
- The same chart gives the same PDF content every time. The system adds the date and a file identifier, so the bytes of two files still differ.
- SVG covers `grouped-column` only, in both directions, with change arrows, lines at a value and axis breaks. A data table, letters on the marks, patterns and names that stand upright below the plot are refused. The file names its font family and does not embed it, so a reader without the font shows another one.
- `ChartGraphicsScene` draws every qualified profile. Marks without data keys of their own are numbered, so their IDs follow the order of the rows. Pictures are PNG or JPEG files there, on Apple platforms also WebP, with at most 4096 pixels on a side, and a missing one is an error. Elsewhere a JPEG that its camera noted as lying on its side stays so. A data table without room is an error that names the needed size. `ChartStyle.values` and `ChartStyle.grid` reach only the scene, `values` only columns and bars, a cut axis keeps its normal grid, a cut bar its value outside, and with letters in the marks values stand outside. Numbers in the pieces of a stack always stand in the middle, a piece without room has none, and the axis then stays. `interaction` is accepted for profiles whose marks belong to rows, and only the scene shows its texts so far; `ChartView` does not.
- PDF files have no accessibility tags. Host images stay raster images in them.
- `bounded-value-gauge` marks the limits of its zones. The zones have no colours, because the contract does not say what they mean.
- `ordered-event-timeline` names at most 30 periods on the axis. The plan reports how many, and the table has all.
- A plan does not hold the pictures of `image-scatter`. `ChartPictures.images(in:)` decodes them from the request, up to 4096 pixels on a side, and the host passes them to `ChartScene`.
- No animation.
- Zoom works on numeric axes, up to 32 times. Axes with categories stay complete, so a chart with two of them does not zoom. Dates, names and logarithmic axes keep the ticks they have; far inside, none may be visible. Zooming is part of the live view only.
- A map notices a missing region only when the request lists all regions in `regions`.

## Versions

- The evidence belongs to the colours and fonts of Swift-Style-Engine 2.0.0. The package accepts every later 2.x version, so an app can use a newer one. If that version changes colours or fonts of `diagram-v1`, the charts follow it, but their pictures have not been reviewed with it.
- Before 1.0 a minor version may change the API.
- The contracts come from the resolved version of Swift-Diagram-Catalog. For 74 profiles the package also accepts its [earlier input format](../Contracts/README.md#two-input-formats), which will be removed later.
