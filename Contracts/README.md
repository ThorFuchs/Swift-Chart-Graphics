# Input contracts

The contracts live in [Swift-Diagram-Catalog](https://github.com/ThorFuchs/Swift-Diagram-Catalog), in the module `DiagramProfiles`. This package has no copy of them. A change of a contract is made there. `ChartContract` gives the purpose, the constraints, the schemas and the example of each of the 130 profiles.

[Decisions.md](Decisions.md) says how the planners read what a schema leaves open.

## Two input formats

A request may follow the contract of the catalogue or, for 74 of the 130 profiles, an earlier format, which [EarlierInputs.json](../Sources/ChartGraphicsCore/EarlierInputs.json) keeps. The other profiles have one format. A request that follows neither is reported against the format whose field names it uses.

The earlier format is the one of this package up to version 0.3.0, or else the one of catalogue 0.1.0. The main difference: earlier rows carried positions that the caller had to calculate, such as the corners of a treemap or the seats of a parliament. Today the rows carry the measured values, and `CatalogueInput.swift` and `CatalogueLayout.swift` derive what the planners read. Orders are lists instead of text with commas, and texts that allowed only one wording are gone from the context. The data table and the errors keep the fields of the request.

The earlier format is meant for a transition and will be removed in a later version.

## Earlier keys

A key that the catalogue has renamed or merged leads to the type of today. The data then has to follow the contract or the earlier format of that type. If it does not, the error says what has changed. `ChartContract.forward(from:)` gives the new key.

## Examples

[Examples.json](../Sources/ChartGraphicsCore/Examples.json) holds one small request per profile. The reviewed pictures and the evidence draw these, so a new example in the catalogue does not outdate them. The gallery shows the examples of the contracts, and the tests draw them too.

`python3 Scripts/check-catalog.py` checks the registry. With Python jsonschema, `--schemas` also checks all examples against the contracts. It reads them from the checkout that SwiftPM resolved, or else clones the lowest accepted version. After a change of the rules, record and review the rejection fixture with `RECORD_REJECTIONS=1 swift test --filter rejections`.
