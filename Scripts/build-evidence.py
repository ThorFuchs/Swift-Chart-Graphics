#!/usr/bin/env python3
"""Turn the results of one run into Evidence/ and the states in Profiles.json.

usage: build-evidence.py stamp DIR --commit SHA     before the run: say which sources it draws
       build-evidence.py pass DIR                   when every test and build of the run has passed
       build-evidence.py build DIR --run URL        after the run: check everything and write Evidence/
       build-evidence.py verify                     is Evidence/ still about the files in this checkout?

DIR holds source.json (from `stamp` and `pass`), render/ (from `chart-gallery render`), and the files macos.jsonl and ios.jsonl
that the tests write to `CHART_EVIDENCE`. Every check fails when its evidence is absent, given twice, about other
sources or contradictory. A profile is qualified only if every check passes in every theme. Nothing is fetched."""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import re
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import catalogue
import semantics

ROOT = Path(__file__).resolve().parents[1]
CONTEXTS = ("standard", "editorial", "midnight")
# The default look is tested in the rounded profile, which has a light and a dark theme.
REFINED = ("standard", "midnight")
FACE = "SourceSans3-Regular"
ROLES = 8


def digest(data):
    return hashlib.sha256(data).hexdigest()


def file_digest(path):
    return digest(path.read_bytes()) if path.is_file() else None


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def source_digest(root):
    """One digest over everything that decides the drawing. The states in Profiles.json are results, so they do not count."""
    total = hashlib.sha256()
    files = [root / "Package.swift", *(p for p in (root / "Sources").rglob("*") if p.is_file())]
    for path in sorted(files, key=lambda p: p.relative_to(root).as_posix()):
        if path.name.startswith("."):
            continue
        data = path.read_bytes()
        if path.name == "Profiles.json":
            data = json.dumps([{k: v for k, v in p.items() if k != "state"} for p in json.loads(data)], sort_keys=True).encode()
        total.update(f"{path.relative_to(root).as_posix()}\0{digest(data)}\n".encode())
    return total.hexdigest()


def input_digest(example):
    return digest(json.dumps(example, sort_keys=True, ensure_ascii=False).encode())


def constant(root, path, name):
    return re.search(name + r' = "([^"]+)"', (root / path).read_text(encoding="utf-8")).group(1)


# MARK: Reading a run

class Run:
    """The files of one run, indexed. Lines that appear twice or come from other sources are kept as problems."""

    def __init__(self, root, folder):
        self.folder = folder
        self.problems = []
        self.style = constant(root, "Sources/ChartGraphicsStyles/ChartTheme.swift", "styleRevision")
        self.renderer = constant(root, "Sources/ChartGraphicsSwiftUI/ChartScene.swift", "rendererVersion")
        self.source = self.read("source.json") or {}
        if self.source.get("sources") != source_digest(root):
            self.problems.append("the run drew other sources than this checkout")
        if self.source.get("passed") is not True:
            self.problems.append("not every test of the run has passed")
        self.report = self.read("render/report.json") or {"entries": [], "faces": {}}
        self.versions("render/report.json", self.report)
        self.drawings, self.double = {}, set()
        for entry in self.report["entries"]:
            key = (entry["selector"], entry["context"])
            if key in self.drawings:
                self.double.add(key)
            self.drawings[key] = entry
        self.lines = {}
        self.systems = {}
        for name, target in (("macos.jsonl", "macOS"), ("ios.jsonl", "iOS simulator")):
            path = folder / name
            if not path.is_file():
                self.problems.append(f"{name} is missing")
                continue
            for text in path.read_text(encoding="utf-8").splitlines():
                line = json.loads(text)
                self.versions(name, line)
                if line["target"] != target:
                    self.problems.append(f"{name} has a line from {line['target']}")
                self.systems[target] = line["system"]
                key = (target, line["check"], line["selector"], line.get("context") or line.get("picture"))
                if key in self.lines:
                    self.double.add(key)
                self.lines[key] = line
        self.problems = list(dict.fromkeys(self.problems))

    def read(self, name):
        path = self.folder / name
        if path.is_file():
            return load(path)
        self.problems.append(f"{name} is missing")
        return None

    def versions(self, name, value):
        for field, wanted in (("styleRevision", self.style), ("rendererVersion", self.renderer)):
            if field in value and value[field] != wanted:
                self.problems.append(f"{name} was made with another {field}")

    def tested(self, target, check, selector, detail=None):
        """Problems of one line of the tests."""
        key = (target, check, selector, detail)
        if key in self.double:
            return [f"{check} on {target} is given twice"]
        if key not in self.lines:
            return [f"{check} on {target} has no result"]
        return [] if self.lines[key]["passed"] is True else [f"{check} on {target} failed"]


# MARK: The checks

def squeeze(text):
    # The extracted text has other spaces and line ends than the plan, and may join letters.
    for joined, letters in (("\ufb00", "ff"), ("\ufb01", "fi"), ("\ufb02", "fl"), ("\ufb03", "ffi"), ("\ufb04", "ffl"), ("\u2010", "-"), ("\u00ad", "")):
        text = text.replace(joined, letters)
    return re.sub(r"\s+", "", text)


def expected_words(plan, panels):
    """Every word that the page has to contain. Labels that the layout reports as left out are not expected."""
    words = Counter()

    def add(text, sign=1):
        for word in text.split():
            words[squeeze(word)] += sign

    for entry in plan["legend"]:
        add(entry["label"])
    if plan.get("colorScale"):
        add(plan["colorScale"]["title"])
        for tick in plan["colorScale"]["ticks"]:
            add(tick["label"])
    for note in plan["notes"]:
        add(note)
    for panel, layout in zip(plan["panels"], panels):
        add(panel.get("title") or "")
        for side in ("x", "y"):
            axis = panel[side]
            if axis["hidden"]:
                continue
            add(axis["title"])
            names = axis["scale"].get("category", {}).get("_0")
            labels = names if names is not None else [t["label"] for t in axis["ticks"]]
            if side == "x":
                labels = labels[::layout["labelStep"]]
            for label in labels:
                if label not in layout["shortenedNames"]:
                    add(label)
        for layer in panel["layers"]:
            for label in layer.get("labels", {}).get("_0", []):
                add(label["text"])
        for text in layout["omittedLabels"]:
            add(text, -1)
    return +words


def missing_words(plan, drawing):
    text = squeeze(drawing["pdf"]["text"])
    return [word for word, count in expected_words(plan, drawing["panels"]).items() if text.count(word) < count]


def check_export(drawing, plan, contract):
    pdf, problems = drawing["pdf"], []
    if pdf["pages"] != 1 or (pdf["width"], pdf["height"]) != (drawing["width"], drawing["height"]):
        problems.append("the page has another size or number")
    if plan is None:
        return problems + ["there is no plan to compare the text with"]
    words = expected_words(plan, drawing["panels"])
    if not words:
        problems.append("the plan has no text, so nothing shows that text survives")
    lost = missing_words(plan, drawing)
    if lost:
        problems.append("text missing in the PDF: " + ", ".join(lost[:5]))
    if not pdf["fonts"]:
        problems.append("the PDF names no font")
    for font in pdf["fonts"]:
        if not re.fullmatch(r"([A-Z]{6}\+)?" + FACE, font["name"]):
            problems.append(f"the PDF uses the face {font['name']}")
        if not font["embedded"] or font.get("programBytes", 0) <= 0:
            problems.append(f"{font['name']} is not embedded")
    assets = {row["asset"] for row in contract["example"]["data"] if isinstance(row, dict) and row.get("asset")}
    if len(pdf["rasters"]) > len(assets):
        problems.append(f"{len(pdf['rasters'])} raster images for {len(assets)} images of the host")
    return problems


def check_faces(run, context):
    """Eight roles, every one with the pinned face and the digest of its file."""
    faces = run.report["faces"].get(context, []) if isinstance(run.report["faces"], dict) else []
    if len(faces) != ROLES:
        return [f"{len(faces)} of {ROLES} typography roles have a verified face"]
    wrong = [f for f in faces if not re.fullmatch(rf"[\w.]+ {FACE} [0-9a-f]{{64}} [\d.]+ pt", f)]
    return [f"unexpected face: {f}" for f in wrong]


def picture_problems(run, root, review, selector, name):
    """The test compared a picture, the picture is still in the repository, and somebody has looked at exactly that one."""
    problems = run.tested("macOS", "baseline", selector, name)
    if problems:
        return problems, None
    line = run.lines[("macOS", "baseline", selector, name)]
    current = file_digest(root / "Tests/Baselines" / selector / (line.get("file") or "?"))
    if current is None or current != line.get("sha256"):
        return [f"the compared picture {line.get('file')} is not the one in the repository"], None
    if review.get("images", {}).get(line["file"]) != current:
        return [f"nobody has reviewed the present picture {line['file']}"], None
    return [], {"file": line["file"], "sha256": current}


def refined_problems(run, root, review, selector, context):
    """The default look: the PDF shows the picture, and where a reviewed picture exists, it is still that one."""
    problems, name = run.tested("macOS", "refined", selector, context), f"refined-{context}.png"
    folder = root / "Tests/RefinedBaselines" / selector
    if not (folder / name).is_file() and name not in review.get("refined", {}) and ("macOS", "refined-picture", selector, context) not in run.lines:
        return problems, None
    compared = run.tested("macOS", "refined-picture", selector, context)
    if compared:
        return problems + compared, None
    line = run.lines[("macOS", "refined-picture", selector, context)]
    # macOS 27.0 may have a picture of its own, as in Tests/Baselines.
    name = line.get("file") or name
    current = file_digest(folder / name)
    if current is None or current != line.get("sha256"):
        return problems + [f"the compared picture {name} is not the one in the repository"], None
    if review.get("refined", {}).get(name) != current:
        return problems + [f"nobody has reviewed the present picture {name}"], None
    return problems, {"file": name, "sha256": current}


def check_context(run, root, contract, review, selector, context, plan):
    checks = {}
    entry = run.drawings.get((selector, context))
    drawing = entry and entry.get("drawing")
    if (selector, context) in run.double:
        absent = ["drawn twice in one run"]
    elif entry is None:
        absent = ["not drawn"]
    elif drawing is None:
        absent = ["drawing failed: " + str(entry.get("failure"))]
    else:
        absent = []
        for kind in ("pdf", "png"):
            if file_digest(run.folder / "render" / selector / f"{context}.{kind}") != drawing[kind + "SHA256"]:
                absent.append(f"the {kind.upper()} file is missing or differs from the report")
    picture, baseline = picture_problems(run, root, review, selector, context)
    rendering = absent + run.tested("macOS", "draws", selector, context) + picture
    if drawing:
        if not drawing["panels"] or max(p["deviation"] for p in drawing["panels"]) >= 0.5:
            rendering.append("the marks are half a point or more from their axis")
        if drawing["edgePixels"]:
            rendering.append(f"{drawing['edgePixels']} pixels touch the edge of the page")
    checks["rendering"] = rendering
    checks["renderingIOS"] = run.tested("iOS simulator", "draws", selector, context)
    checks["export"] = absent + (check_export(drawing, plan, contract) if drawing else []) \
        + run.tested("macOS", "pdf-picture", selector, context) + run.tested("iOS simulator", "pdf-picture", selector, context)
    checks["style"] = check_faces(run, context)
    return checks, drawing, baseline


def judge(run, root, selector, contract, rejected, review):
    """All checks of one profile: `{check: [problems]}`, with the theme in the name where there is one."""
    checks = {"run": list(run.problems)}
    plan_path = run.folder / "render" / selector / "plan.json"
    plan = load(plan_path) if plan_path.is_file() else None
    checks["contract"] = [] if len(rejected) >= 5 and "schema" in rejected.values() else ["fewer than five rejected inputs"]
    if plan is None:
        checks["semantics"] = checks["accessibility"] = ["there is no plan"]
    elif plan["selector"] != selector:
        checks["semantics"] = checks["accessibility"] = [f"the plan belongs to {plan['selector']}"]
    else:
        checks["semantics"] = semantics.drawn(contract, plan)
        checks["accessibility"] = semantics.spoken(contract, plan)
    # The view that people use has to say and select the same as the plan.
    checks["accessibility"] = checks["accessibility"] + run.tested("macOS", "accessibility-tree", selector) \
        + run.tested("macOS", "selection", selector) + run.tested("iOS simulator", "selection", selector)
    contexts, drawings = {}, {}
    for context in CONTEXTS:
        found, drawing, baseline = check_context(run, root, contract, review, selector, context, plan)
        drawings[context] = drawing
        contexts[context] = {"baseline": baseline}
        for name, problems in found.items():
            checks[f"{name}/{context}"] = problems
    for context in REFINED:
        checks[f"refined/{context}"], contexts[context]["refined"] = refined_problems(run, root, review, selector, context)
    # The simulator draws the default look in the dark theme.
    checks["refinedIOS"] = run.tested("iOS simulator", "contract-draws", selector, "midnight")
    keys = None
    if drawings["standard"] and drawings["standard"]["redundancyKeys"]:
        checks["rendering/keys"], keys = picture_problems(run, root, review, selector, "keys")
    return checks, plan, drawings, contexts, keys


# MARK: Writing

def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def replace_state(text, key, state):
    """The registry keeps its own layout; only the state changes."""
    start = text.index(json.dumps(key))
    open_, close = text.rindex("{", 0, start), text.index("}", start)
    record = text[open_:close]
    old = json.loads(record + "}")["state"]
    return text[:open_] + record.replace(f'"{old}"', f'"{state}"') + text[close:]


def limits_of(looked, plan, drawing):
    limits = list(looked.get("limits", []))
    if drawing:
        omitted = [t for p in drawing["panels"] for t in p["omittedLabels"]]
        shortened = [t for p in drawing["panels"] for t in p["shortenedNames"]]
        if omitted:
            limits.append(f"Direct labels without room at {drawing['width']:g} × {drawing['height']:g} pt: " + ", ".join(omitted))
        if shortened:
            limits.append("Names that may end in an ellipsis: " + ", ".join(shortened))
        if drawing["pdf"]["rasters"]:
            limits.append("Host images stay raster images in the PDF.")
        if not drawing["audioGraph"]:
            limits.append("No audio graph, because the vertical axis is not one measured quantity.")
    return limits


def build(root, folder, run_name):
    run = Run(root, folder)
    contracts = catalogue.drawn(root)
    rejections = load(root / "Tests/ChartGraphicsTests/Fixtures/Rejections.json")
    review = load(root / "Tests/Baselines/review.json")
    registry_path = root / "Sources/ChartGraphicsCore/Profiles.json"
    registry_text = registry_path.read_text(encoding="utf-8")
    source = {"commit": run.source.get("commit"), "sources": run.source.get("sources"), "run": run_name,
              "systems": run.systems, "styleRevision": run.style, "rendererVersion": run.renderer}
    summary, reasons = [], defaultdict(list)
    for profile in json.loads(registry_text):
        key = profile["id"]
        looked = review["profiles"].get(key, {})
        checks, plan, drawings, contexts, keys = judge(run, root, key, contracts[key], rejections.get(key, {}), looked)
        failed = {name: problems for name, problems in checks.items() if problems}
        state = "qualified" if not failed else "preview" if any(drawings.values()) else "planned"
        for name in failed:
            reasons[name].append(key)
        for context, drawing in drawings.items():
            if drawing:
                contexts[context].update({
                    "png": drawing["pngSHA256"], "pdf": drawing["pdfSHA256"], "renderKey": drawing["renderKey"],
                    "axisDeviationPoints": round(max((p["deviation"] for p in drawing["panels"]), default=0), 6),
                    "axisLabels": [p["axisLabels"] for p in drawing["panels"]], "fonts": drawing["pdf"]["fonts"], "rasters": drawing["pdf"]["rasters"],
                    "words": sum(expected_words(plan, drawing["panels"]).values()) if plan else None, "pdfBytes": drawing["pdfBytes"]})
        standard = drawings["standard"]
        write(root / "Evidence" / f"{key}.json", {
            "selector": key, "batch": profile["batch"], "origin": contracts[key]["origin"], "state": state,
            "checks": {name: not problems for name, problems in checks.items()},
            "problems": failed,
            "input": input_digest(contracts[key]["example"]),
            "plan": file_digest(folder / "render" / key / "plan.json"),
            "contexts": contexts,
            "keys": keys,
            "review": {"by": review["reviewer"], "kind": review["kind"], "date": looked.get("date", review["date"]), "human": looked.get("human")},
            "accessibility": {"items": len(plan["items"]), "tableRows": len(plan["table"]["rows"]), "audioGraph": bool(standard and standard["audioGraph"])} if plan else None,
            "contract": {"rejectedChanges": rejections.get(key, {})},
            "diagnostics": plan["diagnostics"] if plan else [],
            "limits": limits_of(looked, plan, standard),
            "source": source,
        })
        summary.append({"selector": key, "state": state, "failed": sorted(failed)})
        registry_text = replace_state(registry_text, key, state)
    registry_path.write_text(registry_text, encoding="utf-8")
    times = sorted(e["drawing"]["pdfMilliseconds"] for e in run.report["entries"] if e.get("drawing"))
    write(root / "Evidence/report.json", {
        "counts": {state: sum(p["state"] == state for p in summary) for state in ("qualified", "preview", "planned")},
        "failures": {name: {"count": len(keys), "selectors": keys} for name, keys in sorted(reasons.items())},
        **source,
        "faces": run.report["faces"],
        "pdfMilliseconds": {"median": round(times[len(times) // 2], 1), "largest": round(times[-1], 1)} if times else None,
        "peakMemoryMegabytes": round(run.report.get("peakMemoryBytes", 0) / 1e6, 1),
        "review": {"by": review["reviewer"], "kind": review["kind"], "humanReviews": sum(bool(p.get("human")) for p in review["profiles"].values())},
        "notCovered": review["notCovered"],
        "profiles": summary,
    })
    return summary, reasons


def stale(root):
    """Problems of qualified profiles whose evidence is about other files. Used without a new run."""
    problems = []
    examples = load(root / "Sources/ChartGraphicsCore/Examples.json")
    review = load(root / "Tests/Baselines/review.json")["profiles"]
    style = constant(root, "Sources/ChartGraphicsStyles/ChartTheme.swift", "styleRevision")
    renderer = constant(root, "Sources/ChartGraphicsSwiftUI/ChartScene.swift", "rendererVersion")
    for profile in load(root / "Sources/ChartGraphicsCore/Profiles.json"):
        key, path = profile["id"], root / "Evidence" / f"{profile['id']}.json"
        if not path.is_file():
            if profile["state"] == "qualified":
                problems.append(f"{key}: no evidence")
            continue
        evidence = load(path)
        if evidence["selector"] != key or evidence["state"] != profile["state"]:
            problems.append(f"{key}: the registry says {profile['state']}, the evidence {evidence['state']} for {evidence['selector']}")
        if profile["state"] != "qualified":
            continue
        if not evidence["checks"] or not all(v is True for v in evidence["checks"].values()) or set(evidence["contexts"]) != set(CONTEXTS):
            problems.append(f"{key}: qualified without every check")
        if any(f"refined/{context}" not in evidence["checks"] for context in REFINED):
            problems.append(f"{key}: the evidence does not cover the default look")
        reviewed = review.get(key, {}).get("refined", {})
        shown = {p["file"]: p["sha256"] for p in (evidence["contexts"].get(c, {}).get("refined") for c in REFINED) if p}
        folder = root / "Tests/RefinedBaselines" / key
        present = {p.name: file_digest(p) for p in folder.glob("*.png")}
        compared = {name.split(".")[0] for name in shown}
        if present != reviewed or not shown.items() <= present.items() or compared != {name.split(".")[0] for name in present}:
            problems.append(f"{key}: a picture of the default look has changed since its review or since the run")
        if evidence["input"] != input_digest(examples[key]):
            problems.append(f"{key}: the example has changed since the run")
        if (evidence["source"]["styleRevision"], evidence["source"]["rendererVersion"]) != (style, renderer):
            problems.append(f"{key}: the style revision or the renderer version has changed since the run")
        pictures = [c["baseline"] for c in evidence["contexts"].values()] + ([evidence["keys"]] if evidence["keys"] else [])
        for picture in pictures:
            if not picture:
                problems.append(f"{key}: a theme has no reviewed picture")
            elif not picture["sha256"] == file_digest(root / "Tests/Baselines" / key / picture["file"]) == review.get(key, {}).get("images", {}).get(picture["file"]):
                problems.append(f"{key}: {picture['file']} has changed since its review or since the run")
    return problems


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("action", choices=["stamp", "pass", "build", "verify"])
    parser.add_argument("folder", nargs="?", type=Path)
    parser.add_argument("--commit")
    parser.add_argument("--run")
    options = parser.parse_args()
    if options.action == "verify":
        problems = stale(ROOT)
        print("\n".join(problems) or "No qualified profile has stale evidence")
        path = ROOT / "Evidence/report.json"
        if not path.is_file():
            print("Note: there is no run in Evidence/, so no profile may be qualified.")
        elif load(path).get("sources") != source_digest(ROOT):
            print("Note: the sources have changed since the run in Evidence/. The next run has to confirm the states.")
        sys.exit(bool(problems))
    if options.folder is None or (options.action == "stamp") != bool(options.commit) or (options.action == "build") != bool(options.run):
        parser.error("stamp needs DIR and --commit, build needs DIR and --run")
    if options.action == "stamp":
        write(options.folder / "source.json", {"commit": options.commit, "sources": source_digest(ROOT)})
        return
    if options.action == "pass":
        write(options.folder / "source.json", dict(load(options.folder / "source.json"), passed=True))
        return
    summary, reasons = build(ROOT, options.folder, options.run)
    print(dict(Counter(p["state"] for p in summary)))
    for name, keys in sorted(reasons.items()):
        print(f"{len(keys):4} {name}: {', '.join(keys[:3])}{' …' if len(keys) > 3 else ''}")


if __name__ == "__main__":
    main()
