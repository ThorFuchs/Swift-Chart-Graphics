# Evidence

A profile is `qualified` only if every check below passes. A check without evidence fails. One failed profile does not stop the others.

| Check | What is compared | Source |
| --- | --- | --- |
| `run` | The run drew exactly these sources, with this style revision and renderer version, and every one of its steps passed | `source.json`, every result |
| `contract` | At least five wrong inputs are refused | `Tests/ChartGraphicsTests/Fixtures/Rejections.json` |
| `semantics` | Every mark, unit and order against positions worked out again from the input | `Scripts/semantics.py`, `plan.json` |
| `accessibility` | Summary, units, items and table against the input; the accessibility tree of the real view on macOS; selection of every item on both targets | `Scripts/semantics.py`, tests |
| `rendering/<theme>` | Drawing, axis positions, free page edge, and the reviewed picture | Report, tests, `review.json` |
| `rendering/keys` | The picture with letters beside colour, where the legend has them | Tests, `review.json` |
| `renderingIOS/<theme>` | Drawing and PDF in the iOS simulator | Tests |
| `export/<theme>` | Every expected word can be read from the PDF, the only face is Source Sans 3 and embedded, pictures only from the host, page equals picture | Report, tests |
| `refined/<theme>` | The default look, light and dark: every PDF shows its picture, its only face is Inter and embedded. For one profile of every kind, the reviewed picture in `Tests/RefinedBaselines` | Tests, `review.json` |
| `refinedIOS` | The simulator draws the example of the contract in the default look, with every mark on its axis. No picture comparison | Tests |
| `style/<theme>` | Eight typography roles with the digest of their font file | Report |

`semantics.py` does not use the Swift planner. Its rules are written per profile. `Tests/Evidence` takes away or moves every data mark once and expects a failure, and it feeds empty fonts, missing themes, changed pictures and other wrong evidence to the script.

## Review of the pictures

The tests compare pictures automatically. `Tests/Baselines/review.json` says who has looked at them, bound to the digest of each file. A changed picture has to be looked at again. The field `kind` is `model` for a review by Claude. A review by a person goes into the field `human` of a profile, with what it covered. It exists for the light and dark pictures of all profiles except the waterfall, whose connecting lines came later, and the concentric rings, whose gap and hole came with 0.8. `qualified` does not depend on it.

`Tests/Baselines` and the files of the run show the plain finish, because only it draws every word and mark of the plan. The refined finish, which is the default, has the checks `refined` and `refinedIOS`. Its reviewed pictures are in the field `refined` of `review.json`, with their digests. No person has approved those yet.

macOS 27.0 draws some layouts in a test process to other half points. A profile that this concerns has two pictures: `NAME.png` for every other system and `NAME.macOS-27.0.png`. The same holds for `Tests/RefinedBaselines` and `Tests/RoundedBaselines`. `chart-gallery render` gives the `NAME.png` of `Tests/Baselines` on both, so the artifact of a run on 27.0 contains both: `render/` has the first and `differences/` the second. Never put a picture from `differences/` of a run on 27.0 in the place of a `NAME.png` that has a second picture. The refined and the rounded look are drawn by tests only, so their `NAME.png` comes from a Mac with 27.3.

A Mac under heavy load can draw the fine noise of a gradient differently from one run to the next. In one of three runs a refined picture had 44 pixels without a counterpart, with no channel more than 8 steps apart, in another 45. The limit of 12 stays. Repeat such a failure alone on an idle Mac before you look for a cause in the code.

## New evidence

1. The Apple job in CI draws all profiles, runs the tests on macOS and in the simulator, and stores everything in the artifact `render`.
2. Look at new or changed pictures in `differences/`, copy them to `Tests/Baselines` and enter their digests in `review.json`.
3. When the run passes, build the evidence from its artifact and commit it:

```sh
python3 Scripts/build-evidence.py build DIR --run URL
python3 Scripts/build-evidence.py verify
```

`verify` also runs in CI. It fails when a qualified profile has no evidence, or evidence for another example, picture, style revision or renderer version. Other changes of the sources only give a note, because the tests of the same CI run check the drawing.

## Not covered

- The outlines of single glyphs. The face is checked by its file digest before drawing, and by name, embedding and readable text in the PDF.
- The accessibility tree in the iOS simulator. It is read on macOS only.
- See [Limits](Limits.md) for the rest.
