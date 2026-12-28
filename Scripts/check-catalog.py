#!/usr/bin/env python3
"""Check every local fixture without a sibling checkout. Add --schemas for jsonschema,
--style-tag to compare the Swift-Style-Engine tag with the style revision (needs network).

--style-version only prints the reviewed version of Swift-Style-Engine.
--schemas reads the contracts of Swift-Diagram-Catalog, see catalogue.py."""
from collections import Counter
import json
from pathlib import Path
import re
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
def read(path):
    return json.loads((root / path).read_text(encoding="utf-8"))

def require(ok, label):
    if not ok:
        raise ValueError(label)

profiles = read("Sources/ChartGraphicsCore/Profiles.json")
require(len(profiles) == len({p["id"] for p in profiles}) == 135, "profile identities")
require(Counter(p["grade"] for p in profiles) == {"A": 41, "B": 94}, "effort estimates")
require(sum(p["overlay"] for p in profiles) == 27, "custom geometry subset")
require(sum(p["spec"] == "-" for p in profiles) == 36, "local drafts")
require(Counter(p["batch"] for p in profiles) == {
    **{f"CG{i:02}": n for i, n in enumerate([8,18,15,11,16,22,8,6,15,8], start=3)}, "CG17": 3, "CG18": 5
}, "batch totals")

examples = read("Sources/ChartGraphicsCore/Examples.json")
earlier = read("Sources/ChartGraphicsCore/EarlierInputs.json")
require(set(examples) == {p["id"] for p in profiles}, "one example per profile")
require(set(earlier) <= set(examples), "earlier inputs of unknown profiles")

# ChartTheme names the commit of the reviewed Swift-Style-Engine version, the lower bound in Package.swift.
theme = (root / "Sources/ChartGraphicsStyles/ChartTheme.swift").read_text(encoding="utf-8")
manifest = (root / "Package.swift").read_text(encoding="utf-8")
revision = theme.split('styleRevision = "')[1].split('"')[0]
style = re.search(r'/Swift-Style-Engine\.git",\s*from: "([0-9.]+)"', manifest)
require(style, "Package.swift needs Swift-Style-Engine from the reviewed version")
if "--style-version" in sys.argv:
    print(style[1])
    sys.exit()
if "--style-tag" in sys.argv:
    tag = f"refs/tags/{style[1]}"
    listed = subprocess.run(["git", "ls-remote", "https://github.com/ThorFuchs/Swift-Style-Engine.git", tag, tag + "^{}"],
                            check=True, capture_output=True, text=True).stdout.split()
    # An annotated tag lists itself first and its commit last.
    require(listed and listed[-2] == revision, f"Swift-Style-Engine {style[1]} is not the style revision {revision}")

for p in profiles:
    key = p["id"]
    require(len(key.split("/")) == 3 and all(key.split("/")), key)
    require(p["state"] in {"planned","preview","qualified"}, key)
    require(not p["overlay"] or p["grade"] == "B", key)
    require(set(examples[key]) == {"data", "context", "parameters"} and examples[key]["data"], key)
    if p["state"] == "qualified":
        require((root / "Evidence" / (key + ".json")).is_file(), "Missing evidence for " + key)
print("135 distinct selectors, 12 batches")
if "--schemas" in sys.argv:
    from jsonschema import Draft202012Validator
    import catalogue

    def errors(schemas, example):
        """Problems of the three payloads. A contract without a context schema takes no context."""
        out = []
        for prop, field in [("data", "dataSchema"), ("context", "contextSchema"), ("parameters", "parameterSchema")]:
            schema = schemas.get(field, {"type": "object", "additionalProperties": False})
            Draft202012Validator.check_schema(schema)
            out += [error.message for error in Draft202012Validator(schema).iter_errors(example.get(prop, {}))]
        return out

    contracts = catalogue.contracts(examples)
    old = 0
    for key, example in examples.items():
        require(not errors(contracts[key], contracts[key]["example"]), key)
        if errors(contracts[key], example):
            require(key in earlier and not errors(earlier[key], example), key)
            old += 1
    print(f"Schema validation: every example passed, {old} of them in the earlier format")
else:
    print("Schema validation: skipped (use --schemas)")
print("States:", dict(Counter(p["state"] for p in profiles)))
