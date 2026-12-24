# Input contracts

The contracts live in [Swift-Diagram-Catalog](https://github.com/ThorFuchs/Swift-Diagram-Catalog), in the module `DiagramProfiles`. This package has no copy of them. A change of a contract is made there. `ChartContract` gives the purpose, the constraints, the schemas and the example of each of the 137 profiles.

[Decisions.md](Decisions.md) says how the planners read what a schema leaves open.

## Two input formats

Up to version 0.3.0 this package had its own contracts. The catalogue describes 102 of the 137 profiles with the same schemas, and 35 with others. For these 35 a request may follow the contract or the earlier format, which [EarlierInputs.json](../Sources/ChartGraphicsCore/EarlierInputs.json) keeps. A request that follows neither is reported against the format whose field names it uses.

For 29 of the 35 both formats have the same fields. The catalogue is stricter with some values and orders some fields in another way. Six have other fields:

| Profile | Contract in the catalogue | Earlier format |
| --- | --- | --- |
| `keyed-measures/gauge/bounded-value-gauge` | `label`, `value`; the scale and its zones in the context | `name`, `value`, `lower`, `upper` |
| `keyed-measures/gauge/concentric-progress-rings` | `category`, `value`, `maximum` | `name`, `value`, `lower`, `upper`, `unit` |
| `multivariate-observations/scatter/image-scatter` | the pictures in the context | names that the host resolves |
| `trees/hierarchy-layout/radial-hierarchy` | `node`, `parent`, and `value` on the leaves | one root, `depth` and `weight` on every node |
| `indexed-series/state-timing/state-timing-traces` | changes: `signal`, `time`, `state` | intervals: `trace`, `start`, `end`, `state` |
| `indexed-series/timeline/ordered-event-timeline` | `period`, `event`, `section` | `index`, `label` |

`CatalogueInput.swift` derives the rows that these six planners read. The data table and the errors keep the fields of the request. The earlier format is meant for a transition and will be removed in a later version.

## Examples

[Examples.json](../Sources/ChartGraphicsCore/Examples.json) holds one small request per profile. The reviewed pictures and the evidence draw these, so a new example in the catalogue does not outdate them. The gallery shows the examples of the contracts, and the tests draw them too.

`python3 Scripts/check-catalog.py` checks the registry. With Python jsonschema, `--schemas` also checks all examples against the contracts. It reads them from the checkout that SwiftPM resolved, or else clones the lowest accepted version. After a change of the rules, record and review the rejection fixture with `RECORD_REJECTIONS=1 swift test --filter rejections`.
