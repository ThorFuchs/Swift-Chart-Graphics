# Offline contract fixtures

Ten JSON files group the 134 qualified selectors by work package. Their tests run from this repository alone. The examples describe inputs to a renderer, not its output.

The 104 entries marked `upstream-draft` adapt [Swift-Diagram-Engine at 21f6cc8](https://github.com/ThorFuchs/Swift-Diagram-Engine/tree/21f6cc8b5738c918744a64996fc9502457966852/catalog) under the [Apache 2.0 license](../LICENSE). Each entry preserves the input schema, context schema, constraints, parameter schema and example values. The one addition is the optional context field `regions` of the grid choropleth, see [Decisions.md](Decisions.md). The format was converted from YAML to JSON. External rendering code and gallery references were omitted. The public [catalogue](https://github.com/ThorFuchs/Swift-Diagram-Engine/blob/21f6cc8b5738c918744a64996fc9502457966852/catalog/unified-x06/profiles.tsv) supplies purposes and qualified identities. The `spec` field of [Profiles.json](../Sources/ChartGraphicsCore/Profiles.json) identifies the original relative path.

The 30 `local-draft` entries have no upstream specimen at that revision. They use small original examples and deliberately narrow schemas. [Decisions.md](Decisions.md) fixes what they leave open. Empty parameter objects describe the draft only. Do not treat these as upstream contracts or silently change their origin.

Run `python3 Scripts/check-catalog.py` from the package root. With Python jsonschema installed use `python3 Scripts/check-catalog.py --schemas` to validate all three payloads per profile against JSON Schema Draft 2020-12. Neither command executes provider code or proves statistical correctness.

The package bundles a merged copy as `Sources/ChartGraphicsCore/Contracts.json`. After a change here, run `python3 Scripts/check-catalog.py --write`, then record and review the rejection fixture with `RECORD_REJECTIONS=1 swift test --filter rejections`.
