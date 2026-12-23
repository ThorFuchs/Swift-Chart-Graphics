#!/usr/bin/env python3
"""Write Evidence/ from a render report, the reviewed baselines and the test fixtures.

usage: build-evidence.py REPORT_JSON --commit SHA --run URL

REPORT_JSON comes from `swift run chart-gallery render DIR`. Every check is computed again from the
files. A profile with a failed check keeps the state `preview`. Nothing is fetched."""
import argparse
import hashlib
import json
from pathlib import Path

root = Path(__file__).resolve().parents[1]


def read(path):
    return json.loads((root / path).read_text(encoding="utf-8"))


def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest() if path.is_file() else None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report")
    parser.add_argument("--commit", required=True)
    parser.add_argument("--run", required=True)
    options = parser.parse_args()

    report = json.loads(Path(options.report).read_text(encoding="utf-8"))
    drawn = {entry["selector"]: entry for entry in report["entries"]}
    contracts = read("Sources/ChartGraphicsCore/Contracts.json")
    rejections = read("Tests/ChartGraphicsTests/Fixtures/Rejections.json")
    review = read("Tests/Baselines/review.json")
    registry_path = root / "Sources/ChartGraphicsCore/Profiles.json"
    registry_text = registry_path.read_text(encoding="utf-8")
    profiles = json.loads(registry_text)

    summary = []
    for profile in profiles:
        key = profile["id"]
        entry = drawn.get(key)
        baselines = {name: digest(root / "Tests/Baselines" / key / f"{name}.png") for name in ("standard", "midnight") + (("keys",) if entry and entry["redundancyKeys"] else ())}
        rejected = rejections.get(key, {})
        looked = review["profiles"].get(key, {})
        images = 0
        if entry:
            images = len(entry["pdf"].get("rasters", []))
        expected_images = len({row.get("asset") for row in contracts[key]["example"]["data"] if isinstance(row, dict) and row.get("asset")})
        checks = {
            "contract": len(rejected) >= 5 and "schema" in rejected.values(),
            "semantics": bool(entry) and entry["items"] > 0,
            "rendering": bool(entry) and entry["deviation"] < 0.5 and all(baselines.values()) and looked.get("reviewed") is True,
            "accessibility": bool(entry) and entry["items"] > 0,
            "export": bool(entry) and entry["pdf"]["pages"] == 1 and images <= expected_images
                      and all(font["embedded"] and "SourceSans3" in font["name"] for font in entry["pdf"]["fonts"]),
            "style": len(report["faces"]) == 8,
        }
        state = "qualified" if all(checks.values()) else "preview" if entry else "planned"
        limits = list(looked.get("limits", []))
        if entry and entry["omittedLabels"]:
            limits.append("Direct labels without room at 480 × 270 pt: " + ", ".join(entry["omittedLabels"]))
        if entry and entry["shortenedNames"]:
            limits.append("Names that may end in an ellipsis: " + ", ".join(entry["shortenedNames"]))
        if images:
            limits.append("Host images stay raster images in the PDF.")
        if entry and not entry["audioGraph"]:
            limits.append("No audio graph, because the vertical axis is not one measured quantity.")
        write(root / "Evidence" / f"{key}.json", {
            "selector": key,
            "batch": profile["batch"],
            "origin": contracts[key]["origin"],
            "state": state,
            "checks": checks,
            "contract": {"rejectedChanges": rejected},
            "rendering": {"baselines": baselines, "axisDeviationPoints": round(entry["deviation"], 6), "axisLabels": entry["axisLabels"],
                          "diagnostics": entry["diagnostics"]} if entry else None,
            "accessibility": {"items": entry["items"], "audioGraph": entry["audioGraph"]} if entry else None,
            "export": {"pdf": entry["pdf"], "bytes": entry["pdfBytes"], "milliseconds": round(entry["pdfMilliseconds"], 1),
                       "renderKey": entry["renderKey"]} if entry else None,
            "limits": limits,
            "source": {"commit": options.commit, "run": options.run, "system": report["system"], "styleRevision": report["styleRevision"],
                       "rendererVersion": report["rendererVersion"]},
        })
        summary.append({"selector": key, "state": state, "failed": [name for name, ok in checks.items() if not ok]})
        # The registry keeps its own layout; only the state changes.
        registry_text = replace_state(registry_text, key, state)
    registry_path.write_text(registry_text, encoding="utf-8")

    times = sorted(entry["pdfMilliseconds"] for entry in report["entries"])
    write(root / "Evidence/report.json", {
        "counts": {state: sum(p["state"] == state for p in summary) for state in ("qualified", "preview", "planned")},
        "commit": options.commit, "run": options.run, "system": report["system"], "faces": report["faces"],
        "styleRevision": report["styleRevision"], "rendererVersion": report["rendererVersion"],
        "pdfMilliseconds": {"median": round(times[len(times) // 2], 1), "largest": round(times[-1], 1)},
        "peakMemoryMegabytes": round(report["peakMemoryBytes"] / 1e6, 1),
        "commands": ["python3 Scripts/check-catalog.py --schemas", "swift test", "swift test -c release -Xswiftc -enable-testing",
                     "swift run chart-gallery render DIR", "python3 Scripts/build-evidence.py DIR/report.json --commit SHA --run URL"],
        "notCovered": review["notCovered"],
        "profiles": summary,
    })
    print({p["state"] for p in summary}, sum(p["state"] == "qualified" for p in summary), "qualified")
    for p in summary:
        if p["failed"]:
            print(p["selector"], p["failed"])


def replace_state(text, key, state):
    start = text.index(json.dumps(key))
    open_, close = text.rindex("{", 0, start), text.index("}", start)
    record = text[open_:close]
    old = json.loads(record + "}")["state"]
    return text[:open_] + record.replace(f'"{old}"', f'"{state}"') + text[close:]


main()
