# Known limits

## Not verified

- **VoiceOver by ear.** Tests read the accessibility tree, the summaries, the items and the audio graph. Nobody has listened to VoiceOver or used the charts with a braille display.
- **Real devices and older systems.** The tests run on the CI machine and in the iOS simulator. The deployment floor of macOS 15 and iOS 18 is checked by the compiler only.
- **Colour vision.** Swift-Color marks its palettes as candidates without a colour vision review. Dashes, symbols and letters repeat the category, so colour is never the only sign.
- **Statistical fitness.** The package checks the form of prepared data. It cannot tell whether an estimate, density or interval was computed well.

## By design

- At most three categories by colour. More need a central extension in Swift-Styles.
- At most 10 000 rows per chart, 2000 pictorial symbols, 64 child charts and 1000 rows or columns in a grid.
- At most 500 items as single accessibility elements. The table holds all rows.
- Text keeps the size of the style, 12 pt. It does not follow Dynamic Type. `ChartTableView` does.
- Quantitative colours stay the same on a dark background, so dark steps have little contrast to it.
- Direct labels are left out when they would overlap or do not fit. The layout log names them.
- No layout of graphs or trees, no routing, no map projection, no network access.
- PDF files have no accessibility tags. Host images stay raster images in them.
- No animation.

## Before a release

- Swift-Styles is pinned to a revision, because no tagged release contains `diagram-v1`. SwiftPM does not let a tagged package depend on a revision, so a release needs a Swift-Styles tag first.
- `Contracts` for the 30 local drafts are proposals of this repository. See [Decisions.md](../Contracts/Decisions.md).
