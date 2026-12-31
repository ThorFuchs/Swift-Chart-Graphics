# Architecture decision 001 · Native projection of measured data

Development baseline for Swift 6.4, macOS 15+ and iOS 18+. Use one semantic plan for the interactive view and static output. Keep document storage, parsing source languages, renderer registration and provider choice with the host. This package can build without any app or higher-level diagram engine.

## Package boundaries

| Product | Responsibilities |
| --- | --- |
| ChartGraphicsCore | Stable qualified IDs, local inventory, validated data and typed plans. No dependency on SwiftUI, Charts or a style provider. |
| ChartGraphicsStyles | Portable resolution of the chosen Swift-Style-Engine profile. Semantic roles, protected data, palette order and physical dimensions. |
| ChartGraphicsScene | Finished panel to `DiagramScene` of Swift-DiagramKit, with an axis layout of its own. No Swift Charts, no font files: the host measures. It is to replace the drawing of ChartGraphicsSwiftUI and the SVG writer, one group of profiles after the other. |
| ChartGraphicsSwiftUI | Exact face lookup, Swift Charts marks, custom SwiftUI geometry and interaction. |
| ChartGraphicsExport | Static projection through ImageRenderer into a PDF context. SVG is written from the finished panel and the plot frame that Swift Charts chose, in ChartGraphicsStyles without a system framework. Export fidelity needs separate verification. |
| ChartGraphicsGallery | Offline gallery of every registered profile. Also material for tests and evidence. |

One `ChartPlan` type carries all profiles. It holds panels with explicit axes and ticks, twelve kinds of typed layer, a legend, notes, diagnostics, accessible items, the data table and the note on gathered members. Each profile has a planner in `Sources/ChartGraphicsCore/Recipes`, and one renderer draws every plan. There is no universal dictionary after planning and there is no renderer per profile. Validation is portable. Resolve the appearance once per revision outside repeated view evaluation. Apple view construction and PDF drawing use the main actor.

## Input and ownership

1. Select the complete model/family/profile key. Reject unqualified names. A key from before a type was renamed or merged leads to the type of today, as the catalogue says.
2. Check data, context and parameters against the [contract](../Contracts/README.md), then enforce semantic constraints. `CatalogueInput` derives the rows of six planners whose shape differs from the contract. Report the offending field and row, with the original identity. Do not repair missing observations, interpolate gaps or recompute prepared estimates implicitly. Samples and already summarized inputs carry different obligations.
3. Produce an immutable plan with data identity, declared ordering, quantitative domains and units. Resolve topology and coordinate conventions before styling. Keep ordering stable for ties and time zone or calendar explicit for civil data.
4. Bind style by role. Map semantic coordinates to Charts marks. Additional overlays use the measured plot frame with one forward and reverse transform. Clip deliberately. Label collision, selection and accessible navigation need the same transform.
5. The host owns interactive state. Selection and the visible part (`ChartViewport`) must leave static export unchanged unless the caller requests a documented annotation. Provide text summaries and a data table or equivalent navigation. Keep input order and identity available for assistive technology.

Prepared graphs and hierarchies consume supplied geometry. Route planning, tree layout and graph solving belong outside this package. A tile map keeps its supplied locations. It does not infer a projection or fetch geographic data. Profile families outside this inventory belong to separate project decisions.

## Style contract

Use [Swift-Style-Engine 2.0.0](https://github.com/ThorFuchs/Swift-Style-Engine/blob/2.0.0/Docs/DiagramProfile.md) as a development dependency. Its [external client](https://github.com/ThorFuchs/Swift-Style-Engine/tree/2.0.0/Clients/10-DiagramProfile) demonstrates the paired theme and exact bindings. The original 0.1.0 candidates resolve only two diagram roles together. Do not combine independent candidate bindings.

- Choose `DiagramProfile.v1` explicitly. Keep the profile name, context, style revision and any document overrides with the request. Standard uses the empty context, with editorial and midnight as named alternatives. Preserve existing document choices. Unknown profiles and missing resources produce errors.
- Swift-Style-Engine owns DTCG resolution, semantic assignment and typography bindings. Swift-Color owns concrete colors and paint resources. Use DesignTokensCore and resolveStrict for portable validation. On Apple enable FontResolution, resolve all required roles and verify actual font bytes. DocumentStyleTokens remains the document bridge. No second design token module, independent theme parser or chart-specific font table.
- Read background, labelColor, areaFill, stroke and strokeWidth through StyleBindings. The sample uses the bound area fill for one measure. Keep axisLabel, legendLabel and chartTitle independent even when their faces coincide. Bind the required roles explicitly as the renderer grows. Do not synthesize bold titles.
- Categorical order is supplied by the binding. This revision has three slots. Reject overflow without a separately qualified central extension. Require a dedicated continuous or diverging scale and explicit missing-data policy where needed. Never cycle colors silently or use a categorical palette as a numeric ramp. Preserve protected colors, scale domains, civil time and geographical identity.
- Use the resolved point size, letter spacing and line height. Typography already converts the diagram profile's 16 CSS px to 12 pt. Convert dimension tokens once only. Keep source pixel parameters distinct from the explicit physical export frame. Validate each mapping before registering a recipe.
- Verify the digest, face index, variation and actual drawn glyph runs. A matching display name cannot establish identity. `ChartAppearance` checks all eight roles against the pinned digest before it creates a font. `PDFInspection` checks that the PDF embeds them.
- A render key should cover selector, normalized data and context, parameters, frame, locale, accessibility settings, style profile and revision, resolved palette, exact faces, text features, renderer version and output. A theme change cannot alter the quantitative input.

## Integration and verification

Swift-Style-Engine is required from the reviewed version up to the next major one, so a host can resolve it together with other packages. The style revision in the render key names the reviewed version. The key also holds the resolved palette and the digests of the faces, so it changes when a newer version changes them. Check a fresh consumer resolving one Swift-Style-Engine, Swift-Color, Swift-Typography and Swift-Fonts graph before promotion. Preserve portability when the Apple host condition is false. Plan the handoff as a downstream adapter with the host owning registration. No upstream dependency on the adapter.

Test the actual SwiftUI view, not only the data model. Inspect PDF geometry, clipping, scales, accessibility and fonts at small and large sizes. A successful PDF page decode proves container validity only. Record rasterized portions and unsupported features. Keep image baselines reproducible with pinned environments, declared scales and no remote assets.

## How a chart is drawn

1. `ChartRequest` holds selector, data, context, parameters and, where wanted, `annotations`, a `valueBreak`, a `dataTable` and `others`. `JSONValue` bounds size, depth and value count.
2. `SchemaValidator` checks the three payloads against the contract from Swift-Diagram-Catalog, or against the earlier format of this package where the two differ. An unknown schema keyword is an error, so a contract cannot carry a rule that nobody checks.
3. The planner checks the semantics and builds the plan. It owns stacking, steps, bins, domains, ticks and number text. Swift Charts never sees an automatic scale, a stack or an interpolation.
4. `ChartScene` resolves every colour, face and image once. After that, drawing cannot fail.
5. `ChartView` draws bars, cells, areas, lines, points, rules and sectors as Swift Charts marks. Shapes, arrows, images and direct labels use `PlotTransform` on the measured plot frame. Tests compare this transform with `ChartProxy` for every profile.
6. `LabelLayout` places direct labels without overlap. A label without room is left out and listed in `ChartScene.log`. The items and the table keep its data.

Shapes lie behind marks, unless they follow bars, areas, lines or cells in the plan. Text is always in front.

Source pixels become points once, in the planner, at 96 px to 72 pt. The export frame is a separate decision of the caller.

## Colour

Categories use the three slots of the style binding. A fourth category is an error. Lines and symbols also differ in dash and shape. Filled marks show letters when the system asks to differentiate without colour or when `ChartOptions.redundancyKeys` is set.

Quantities, missing values and help lines use `chart-scales-v1` from Swift-Style-Engine (`ChartScaleProfile.v1`), and with the rounded profile `ChartScaleProfile.rounded`, which also has eight categories. It names the palettes, the tokens and their order; this package chooses none of them. The style context does not change the palettes, so one value has one colour in every theme. The domain and the centre come from the request.

`ChartTheme(profile:context:scales: nil)` works without that binding. Help lines then have the label colour. A chart that colours a quantity or a missing value is refused with `ChartThemeError.unsupportedStyle`, before anything is drawn. The render key contains the resolved colours of the binding.
