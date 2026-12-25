# Decisions

This page fixes what the schemas leave open. It began with 33 profiles that had no upstream specimen, called local drafts here. Two of them have since been merged into others. Their contracts are in Swift-Diagram-Catalog today, and the table uses the field names of the [earlier format](README.md#two-input-formats). The renderer enforces every rule below and reports the row that breaks it.

General rules for all of them: order in the input is order on the page. A supplied value is never changed, a missing value is never drawn as zero, and an interval, density or position is never computed from other rows unless the table says so.

| Profile | Fixed by this package |
| --- | --- |
| `keyed-measures/bar/faceted-category-column` | One value axis and one category order for all panels. A category that a panel lacks keeps its empty place and is reported. |
| `keyed-measures/unit/isotype-unit` | `perSymbol` says how much one symbol stands for; every value is a whole number of symbols. `symbol` is circle, square, triangle or diamond. At most 2000 symbols. |
| `sample-populations/directional/directional-frequency-rose` | `encoding` is `radius` or `area`. Bins have equal widths, run clockwise from north and may cover part of the circle. The uncovered part is reported. |
| `sample-populations/box/prepared-boxplot` | The five numbers are drawn as supplied. The whisker policy is shown as a note and is not checked against data. |
| `sample-populations/density/violin-density` | One common density scale for all groups. The width of the widest density is 84 % of its lane. |
| `sample-populations/estimate-interval/forest-effect-interval` | The no-effect reference is a dashed line. Level and interval type are shown as a note. |
| `sample-populations/estimate-interval/mean-error-band` | Straight segments join supplied coordinates. No smoothing. |
| `sample-populations/estimate-interval/point-interval-estimate` | Same rules as the forest profile. `groupID` identifies the row. |
| `sample-populations/histogram/repeated-histograms` | One count axis and identical bins for all panels. |
| `multivariate-observations/scatter/bounded-observation-zones` | A zone is `[x0, y0, x1, y1]`. The axes include every observation, inside or outside the zone. The edge belongs to the zone. |
| `multivariate-observations/scatter/faceted-scatter` | Shared domains on both axes. |
| `multivariate-observations/scatter/polar-position-scatter` | `zero` is north, east, south or west. `direction` is clockwise or counterclockwise. The radius starts at zero. |
| `multivariate-observations/scatter/text-scatter` | The text is centred on its position and never moves. Text that would overlap is left out of the drawing and reported by the layout log. The table and the accessible items keep it. |
| `indexed-series/area/faceted-area-series` | Shared domains. `baseline` is a number and all areas start there. |
| `indexed-series/bar/consecutive-period-change` | Periods follow each other in steps of `stride`. The label shows the signed absolute difference, never a percentage. |
| `indexed-series/bar/radial-seasonal-bars` | Bars start at an inner circle that stands for zero. Phases run clockwise from the top. Missing phases are reported. |
| `indexed-series/difference/forecast-interval-bands` | The band shows supplied bounds only. |
| `indexed-series/difference/interval-range-series` | No centre line. |
| `indexed-series/funnel/ordered-stage-funnel` | Widths are centred. The connecting shapes carry no value. No conversion rate is derived. |
| `indexed-series/funnel/stage-funnel-comparison` | Observed and reference widths share centre and scale. |
| `indexed-series/line/faceted-series` | Shared domains. The baseline is a reference line. |
| `indexed-series/line/weighted-series-path` | `segmentWeight` is `source`, `target` or `mean`. Width is linear in the weight, 9 pt at most. Weight zero has no line and is reported. |
| `indexed-series/state-timing/state-timing-traces` | Intervals are half open, so touching intervals do not overlap. A gap stays empty. |
| `indexed-series/timeline/ordered-event-timeline` | Only the ordinal domain is supported. Events with one position stack in input order. |
| `trees/hierarchy-layout/radial-hierarchy` | The angle of a node is its share of the parent's angle, in input order and clockwise from the top. No prepared angles are needed, because they follow from the weights alone. The root is the inner disc and every level below it a ring of the same width. Two or three main branches have a colour each. With another number, leaves and inner nodes differ in tone. Names that do not fit are left out of the drawing and reported by the layout log. |
| `keyed-measures/gauge/bounded-value-gauge` | One value. The arc starts at the lower bound, also when that is not zero, and spans 270°. `overflowPolicy` is `reject` or `mark`. With `mark` the arc ends at the bound, the text keeps the value, and the plan reports it. |
| `keyed-measures/gauge/concentric-progress-rings` | Every ring has its own bounds and unit. 270° are 100 %. The first row is the outer ring. At most 8 rings. `overflowPolicy` works as in the gauge. |
| `indexed-grids/matrix-of-views/matrix-of-views` | The child view is a sparkline. All children share one value scale. A missing cell stays empty and is reported. |
| `indexed-grids/seat-grid/seat-grid` | Positions without a seat are aisles. |
| `graphs/network/positioned-network` | Links have no direction. Self loops are rejected. Nodes without links are drawn. |
| `fields/planar-path/planar-route-paths` | A position is a vertex of the path, not a station. One unit has the same length on both axes. |
| `fields/tile-map/tile-grid-map` | Tiles have equal size. Neither position nor size says anything about area on the ground. |

## Requests in the format of the catalogue

- `bounded-value-gauge`: a value outside the scale is an error. Lines across the arc and numbers beside it mark the limits between the zones, and the accessible item names the zone of the value.
- `concentric-progress-rings`: every ring starts at zero.
- `radial-hierarchy`: a single top part is the inner disc. Several top parts form the first ring around a disc that carries the unit and the sum. At most 8 levels with the disc.
- `state-timing-traces`: a state lasts until the next change of its signal, the last one until `end`, or else until the last change of all signals. A change at the very end has no length and is reported.
- `ordered-event-timeline`: every period is one position, with its name on the axis. A section has a heading over its periods. With more than four events the labels use three heights.
- `image-scatter`: the pictures that are drawn take at most 3 000 000 characters together, each counted as often as it is drawn.

## Decisions for upstream drafts

Upstream constraints apply unchanged. Where they allow several readings, this package reads them as follows. Every reading that affects one drawing also appears in the notes or diagnostics of its plan.

- Text parameters that carry a list are split at commas, or at semicolons with their index (`0: speed; 1: quality`). The index must match the position.
- Bearings run clockwise from north. Another convention is rejected.
- Areas of circles and polar sectors are proportional to the value, with a common maximum per chart.
- A logarithmic colour scale needs positive values. `barycentric` splits each grid cell into two triangles and samples it in small steps.
- `fields/tile-map/tile-grid-map` has one optional context field that upstream lacks: `regions` lists every region the map must show. Then a region that is missing or not declared is an error. Without the list a missing region cannot be noticed.
- Where a contract asks only for amounts and relations, `CatalogueLayout.swift` finds the positions. The same rows always give the same layout. A treemap is squarified for the declared width and height. Packed circles have areas in proportion to their values and never overlap; the space between them has no meaning. A dendrogram aligns its leaves in the order of the rows. A directed network stands in columns from left to right, and only arrows that close a circle run back. Seats and waffle cells are shared out by the largest remainder.
- `fields/planar-path/planar-route-paths` with `showStops` draws a station at every position, and a transfer point where routes share one.
- Image assets are plain identifiers that the host resolves. Paths and URLs are rejected. A request in the format of the catalogue lists its pictures in the context; then the name is only a key.
