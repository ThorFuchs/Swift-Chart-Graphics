# Native chart implementation plan

This page is the original plan and the definition of done. How a profile is qualified is described in [Evidence.md](Evidence.md), the remaining limits are in [Limits.md](Limits.md). The contracts have since moved to Swift-Diagram-Catalog; the links in the table show them as of version 0.3.0. The catalogue has since merged seven of the 137 profiles into others; the numbers below are the original ones.

Swift Charts handles the standard marks and scales. SwiftUI draws additional geometry when a profile needs it. Effort estimates assume a shared validator, style bridge, scene and export path.

| Scope | Profiles | Source evidence |
| --- | ---: | --- |
| A · lower effort | 42 | Includes the eight-profile pilot |
| B · moderate effort | 95 | Includes 29 custom drawing profiles |
| All | 137 | 104 upstream drafts and 33 local contract drafts |

## Ordered work packages

| Issue | Work | Profiles | Local drafts | Contracts |
| --- | --- | ---: | ---: | --- |
| [CG01](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/1) | Build the qualified profile runtime and validation boundary | — | — | Shared |
| [CG02](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/2) | Qualify Swift-Styles, exact faces, data protection and palette limits | — | — | Shared |
| [CG03](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/3) | Deliver the eight-profile Apple Charts pilot | 8 | 0 | [JSON](https://github.com/ThorFuchs/Swift-Chart-Graphics/blob/0.3.0/Contracts/CG03.json) |
| [CG04](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/4) | Complete low-effort category, sample and observation profiles | 19 | 1 | [JSON](https://github.com/ThorFuchs/Swift-Chart-Graphics/blob/0.3.0/Contracts/CG04.json) |
| [CG05](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/5) | Complete low-effort series, grids and sampled curves | 15 | 1 | [JSON](https://github.com/ThorFuchs/Swift-Chart-Graphics/blob/0.3.0/Contracts/CG05.json) |
| [CG06](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/6) | Implement moderate category and composition views | 11 | 1 | [JSON](https://github.com/ThorFuchs/Swift-Chart-Graphics/blob/0.3.0/Contracts/CG06.json) |
| [CG07](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/7) | Implement moderate distributions and uncertainty | 16 | 4 | [JSON](https://github.com/ThorFuchs/Swift-Chart-Graphics/blob/0.3.0/Contracts/CG07.json) |
| [CG08](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/8) | Implement moderate indexed and temporal series | 24 | 6 | [JSON](https://github.com/ThorFuchs/Swift-Chart-Graphics/blob/0.3.0/Contracts/CG08.json) |
| [CG09](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/9) | Implement moderate scatter panels and grids | 8 | 5 | [JSON](https://github.com/ThorFuchs/Swift-Chart-Graphics/blob/0.3.0/Contracts/CG09.json) |
| [CG10](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/10) | Project prepared hierarchies, tiles and network matrices | 7 | 2 | [JSON](https://github.com/ThorFuchs/Swift-Chart-Graphics/blob/0.3.0/Contracts/CG10.json) |
| [CG11](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/11) | Draw custom polar, comparison and distribution overlays | 17 | 8 | [JSON](https://github.com/ThorFuchs/Swift-Chart-Graphics/blob/0.3.0/Contracts/CG11.json) |
| [CG12](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/12) | Draw prepared graph, hierarchy and field overlays | 9 | 2 | [JSON](https://github.com/ThorFuchs/Swift-Chart-Graphics/blob/0.3.0/Contracts/CG12.json) |
| [CG13](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/13) | Qualify SwiftUI interaction, accessibility, static PDF and gallery | — | — | Shared |
| [CG14](https://github.com/ThorFuchs/Swift-Chart-Graphics/issues/14) | Audit all selectors and prepare the consumer handoff | — | — | Shared |
| CG17 | Draw nested sectors, a gauge and progress rings | 3 | 3 | [JSON](https://github.com/ThorFuchs/Swift-Chart-Graphics/blob/0.3.0/Contracts/CG17.json) |

CG01 and CG02 establish the package interfaces. Complete the CG03 pilot before expanding. CG04 and CG05 finish class A. CG06–10 cover the 66 class B profiles without custom overlays. CG11 and CG12 cover the 26 with custom drawing. Begin CG13 alongside the pilot, then extend the gallery to every batch. CG14 reconciles all selectors and test results.

## Definition of done

A selector moves from planned to preview with a real renderer, then to qualified only after verification. Require local input, domain checks, a negative example, a deterministic plan, style tests, live and static rendering, accessibility, the tested targets and an export inspection. Record checked commands and evidence in `Evidence/<model>/<family>/<profile>.json`. Keep unsupported data or output explicit. Gallery presence and schema conformance alone do not qualify a profile.

[Complete selector index](Profiles.md) · [Architecture](Architecture.md) · [Implementation session](Codex.md)
