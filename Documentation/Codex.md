# Single-repository implementation session

Work exclusively in Swift-Chart-Graphics. Use a feature branch based on current main, preserve unrelated work and keep changes, tests, issues and PRs here. SwiftPM can resolve the declared dependencies. No sibling checkout, downstream changes or releases are required. If a provider capability is missing, record the exact blocker in the relevant local issue and continue independent work.

1. Read [Architecture.md](Architecture.md), [Plan.md](Plan.md), the fourteen linked issues and [the contract policy](../Contracts/README.md). Check current CI and the toolchain. Fix any bootstrap compile or test failures first.
2. Run the baseline commands below. Validate the coverage ledger and the initial preview. Do not interpret a planned or preview entry as a completed renderer.
3. Implement CG01 and CG02. Keep one style supplier. Validate the three themes, eight roles and explicit palette overflow. No undocumented fallbacks. Keep the existing source and physical unit boundaries.
4. Finish CG03 with all eight pilot profiles. Start CG13 with a live gallery, export inspection and accessible interaction. Check the original semantics and request schema before reusing a mark builder.
5. Complete CG04 through CG12 in order. Each batch has a matching JSON file. For local drafts document the input decision and supply edge cases. Keep custom drawing limited to justified geometry. Split large batches into independently testable increments. Reuse plans and existing fixtures. Add negative and generated test data where useful.
6. Finish CG13 and CG14. Audit all 134 IDs against evidence, list each unsupported target or input, compare repeated layouts and collect runtime and memory measurements. Open linked reviewable PRs with the commands, screenshots and export findings. Report genuine blockers. Do not publish a release or promote a dependency across repositories.

## Commands

```sh
python3 Scripts/check-catalog.py
# With Python jsonschema installed
python3 Scripts/check-catalog.py --schemas
swift --version
swift package show-dependencies
swift test
swift test -c release
xcodebuild -list
xcodebuild build -scheme ChartGraphicsExport -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
```

On an Apple host also run the package tests on an available iOS simulator using the shared package scheme listed by Xcode. Run portable tests on Linux. Record OS, toolchain, resolved revisions and actual target coverage. The bootstrap CI uses Xcode 27.2 on the platform runner. Qualify 27.3 when available and record any difference. Verify the supported deployment floor without assuming every new SDK API back-deploys.

The completion report must separate contract validation, semantic checks, view rendering, accessibility, PDF inspection and release readiness. Include evidence paths and outstanding issues. Keep unfinished selectors unavailable for production.
