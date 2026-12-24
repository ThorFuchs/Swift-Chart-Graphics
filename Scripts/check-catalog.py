#!/usr/bin/env python3
"""Check every local fixture without a sibling checkout. Add --schemas for jsonschema,
--style-tag to compare the Swift-Styles tag with the style revision (needs network).

--style-version only prints the reviewed version of Swift-Styles.
--write regenerates the bundled contract resource from Contracts/CG*.json."""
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
require(len(profiles) == len({p["id"] for p in profiles}) == 137, "profile identities")
require(Counter(p["grade"] for p in profiles) == {"A": 42, "B": 95}, "effort estimates")
require(sum(p["overlay"] for p in profiles) == 29, "custom geometry subset")
require(sum(p["spec"] == "-" for p in profiles) == 33, "local drafts")
require(Counter(p["batch"] for p in profiles) == {
    **{f"CG{i:02}": n for i, n in enumerate([8,19,15,11,16,24,8,7,17,9], start=3)}, "CG17": 3
}, "batch totals")

batches = {path.stem: read(path) for path in (root / "Contracts").glob("CG*.json")}
require(set(batches) == {p["batch"] for p in profiles}, "batch files")
for key, records in batches.items():
    require(set(records) == {p["id"] for p in profiles if p["batch"] == key}, key)

# The package ships one merged copy of the contracts. It must not drift from the reviewed files.
merged = {key: record for name in sorted(batches) for key, record in batches[name].items()}
text = json.dumps(merged, ensure_ascii=False, separators=(",", ":"), sort_keys=True) + "\n"
bundle = root / "Sources/ChartGraphicsCore/Contracts.json"
if "--write" in sys.argv:
    bundle.write_text(text, encoding="utf-8")
require(bundle.read_text(encoding="utf-8") == text, "Contracts.json is stale, run with --write")

# ChartTheme names the commit of the reviewed Swift-Styles version, the lower bound in Package.swift.
theme = (root / "Sources/ChartGraphicsStyles/ChartTheme.swift").read_text(encoding="utf-8")
manifest = (root / "Package.swift").read_text(encoding="utf-8")
revision = theme.split('styleRevision = "')[1].split('"')[0]
style = re.search(r'/Swift-Styles\.git",\s*"([0-9.]+)"\.\.<"1\.0\.0"', manifest)
require(style, "Package.swift needs Swift-Styles from the reviewed version up to 1.0.0")
if "--style-version" in sys.argv:
    print(style[1])
    sys.exit()
if "--style-tag" in sys.argv:
    tag = f"refs/tags/{style[1]}"
    listed = subprocess.run(["git", "ls-remote", "https://github.com/ThorFuchs/Swift-Styles.git", tag, tag + "^{}"],
                            check=True, capture_output=True, text=True).stdout.split()
    # An annotated tag lists itself first and its commit last.
    require(listed and listed[-2] == revision, f"Swift-Styles {style[1]} is not the style revision {revision}")

for p in profiles:
    key = p["id"]
    require(len(key.split("/")) == 3 and all(key.split("/")), key)
    require(p["state"] in {"planned","preview","qualified"}, key)
    require(not p["overlay"] or p["grade"] == "B", key)
    entry = batches[p["batch"]][key]
    require(entry["origin"] == ("local-draft" if p["spec"] == "-" else "upstream-draft"), key)
    require(entry["purpose"] and entry["constraints"], key)
    for prop, field in [("data","dataSchema"), ("context","contextSchema"), ("parameters","parameterSchema")]:
        schema = entry[field]
        example = entry["example"][prop]
        if "--schemas" in sys.argv:
            from jsonschema import Draft202012Validator
            Draft202012Validator.check_schema(schema)
            Draft202012Validator(schema).validate(example)
    if p["state"] == "qualified":
        require((root / "Evidence" / (key + ".json")).is_file(), "Missing evidence for " + key)
print("137 distinct selectors, 11 batches, 104 upstream drafts, 33 local drafts")
print("Schema validation:", "411 examples passed" if "--schemas" in sys.argv else "skipped (use --schemas)")
print("States:", dict(Counter(p["state"] for p in profiles)))
