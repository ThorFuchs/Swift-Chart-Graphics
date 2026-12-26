"""The qualification has to fail when its evidence is wrong or absent.

Run with `python3 -m unittest discover -s Tests/Evidence`. Five recorded plans stand for all. Set `CHART_PLANS` to the
folder that `chart-gallery render` or the Swift test `plansSurviveTheirFileForm` wrote to damage every plan."""
import copy
import importlib.util
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "Scripts"))
import semantics

spec = importlib.util.spec_from_file_location("build_evidence", REPO / "Scripts/build-evidence.py")
evidence = importlib.util.module_from_spec(spec)
spec.loader.exec_module(evidence)

PLANS = Path(__file__).parent / "Plans"
CONTRACTS = evidence.catalogue.drawn(REPO)
COLUMN = "keyed-measures/bar/vertical-category-column"
IMAGES = "multivariate-observations/scatter/image-scatter"


def plans(folder):
    return {path.parent.relative_to(folder).as_posix(): evidence.load(path) for path in sorted(folder.rglob("plan.json"))}


class Fixture:
    """A small checkout with the recorded profiles, and one complete, passing run."""

    def __init__(self):
        self.temporary = tempfile.TemporaryDirectory()
        base = Path(self.temporary.name)
        self.root, self.run = base / "repo", base / "run"
        shutil.copytree(REPO / "Sources", self.root / "Sources")
        shutil.copy(REPO / "Package.swift", self.root / "Package.swift")
        fixtures = self.root / "Tests/ChartGraphicsTests/Fixtures"
        fixtures.mkdir(parents=True)
        shutil.copy(REPO / "Tests/ChartGraphicsTests/Fixtures/Rejections.json", fixtures)
        self.plans = plans(PLANS)
        registry = self.root / "Sources/ChartGraphicsCore/Profiles.json"
        profiles = [dict(p, state="preview") for p in evidence.load(registry) if p["id"] in self.plans]
        registry.write_text("[\n" + ",\n".join(json.dumps(p) for p in profiles) + "\n]\n", encoding="utf-8")

        review = {"reviewer": "test", "kind": "model", "date": "2026-01-01", "notCovered": [], "profiles": {}}
        entries, lines = [], {"macOS": [], "iOS simulator": []}
        style = evidence.constant(self.root, "Sources/ChartGraphicsStyles/ChartTheme.swift", "styleRevision")
        renderer = evidence.constant(self.root, "Sources/ChartGraphicsSwiftUI/ChartScene.swift", "rendererVersion")

        def line(target, check, selector, **more):
            lines[target].append({"target": target, "system": "test", "styleRevision": style, "rendererVersion": renderer,
                                  "check": check, "selector": selector, "passed": True, **more})

        for selector, plan in self.plans.items():
            folder = self.run / "render" / selector
            folder.mkdir(parents=True)
            (folder / "plan.json").write_text(json.dumps(plan), encoding="utf-8")
            keyed = any(entry.get("key") for entry in plan["legend"])
            images = {}
            for picture in evidence.CONTEXTS + (("keys",) if keyed else ()):
                path = self.root / "Tests/Baselines" / selector / f"{picture}.png"
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(f"{selector} {picture}".encode())
                images[path.name] = evidence.file_digest(path)
                line("macOS", "baseline", selector, picture=picture, file=path.name, sha256=images[path.name])
            review["profiles"][selector] = {"limits": [], "images": images}
            if selector == COLUMN:
                review["profiles"][selector]["refined"] = {}
                for context in evidence.REFINED:
                    path = self.root / "Tests/RefinedBaselines" / selector / f"refined-{context}.png"
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_bytes(f"{selector} refined {context}".encode())
                    review["profiles"][selector]["refined"][path.name] = evidence.file_digest(path)
                    line("macOS", "refined-picture", selector, context=context, file=path.name, sha256=evidence.file_digest(path))
            layout = [{"deviation": 0, "omittedLabels": [], "shortenedNames": [], "labelStep": 1, "axisLabels": "horizontal"} for _ in plan["panels"]]
            text = " ".join(word for word, count in evidence.expected_words(plan, layout).items() for _ in range(count))
            for context in evidence.CONTEXTS:
                digests = {}
                for kind in ("pdf", "png"):
                    (folder / f"{context}.{kind}").write_bytes(f"{selector} {context} {kind}".encode())
                    digests[kind + "SHA256"] = evidence.file_digest(folder / f"{context}.{kind}")
                entries.append({"selector": selector, "context": context, "drawing": {
                    "pdf": {"pages": 1, "width": 480, "height": 270, "rasters": [], "text": text,
                            "fonts": [{"name": "AAAAAB+SourceSans3-Regular", "embedded": True, "programBytes": 9000}]},
                    "pdfBytes": 1, **digests, "width": 480, "height": 270, "planMilliseconds": 1, "pdfMilliseconds": 1, "imageMilliseconds": 1,
                    "panels": copy.deepcopy(layout), "edgePixels": 0, "redundancyKeys": keyed, "audioGraph": True, "renderKey": "k"}})
                for target in lines:
                    line(target, "draws", selector, context=context)
                    line(target, "pdf-picture", selector, context=context)
            for context in evidence.REFINED:
                line("macOS", "refined", selector, context=context)
                line("iOS simulator", "contract-draws", selector, context=context)
            line("macOS", "accessibility-tree", selector)
            for target in lines:
                line(target, "selection", selector)
        faces = [f"component.role{i}.typography SourceSans3-Regular {'0' * 64} 12.0 pt" for i in range(8)]
        self.review, self.lines = review, lines
        self.report = {"styleRevision": style, "rendererVersion": renderer, "faces": {c: list(faces) for c in evidence.CONTEXTS},
                       "peakMemoryBytes": 1, "entries": entries}
        self.source = {"commit": "abc", "passed": True, "sources": evidence.source_digest(self.root)}

    def drawing(self, selector=COLUMN, context="standard"):
        return next(e["drawing"] for e in self.report["entries"] if (e["selector"], e["context"]) == (selector, context))

    def build(self):
        evidence.write(self.root / "Tests/Baselines/review.json", self.review)
        evidence.write(self.run / "render/report.json", self.report)
        evidence.write(self.run / "source.json", self.source)
        for target, name in (("macOS", "macos.jsonl"), ("iOS simulator", "ios.jsonl")):
            (self.run / name).write_text("".join(json.dumps(l) + "\n" for l in self.lines[target]), encoding="utf-8")
        summary, _ = evidence.build(self.root, self.run, "test")
        return {p["selector"]: p for p in summary}


class Qualification(unittest.TestCase):
    def setUp(self):
        self.fixture = Fixture()
        self.addCleanup(self.fixture.temporary.cleanup)

    def only(self, check, selector=COLUMN):
        """The named check fails for the selector, and every other profile stays qualified."""
        result = self.fixture.build()
        self.assertIn(check, result[selector]["failed"])
        self.assertEqual(result[selector]["state"], "preview")
        self.assertTrue(all(p["state"] == "qualified" for key, p in result.items() if key != selector), result)
        report = evidence.load(self.fixture.root / "Evidence/report.json")
        self.assertEqual(report["failures"][check], {"count": 1, "selectors": [selector]})
        self.assertEqual(report["counts"]["qualified"], len(result) - 1)

    def everything(self, problem):
        result = self.fixture.build()
        self.assertTrue(all(p["state"] != "qualified" and "run" in p["failed"] for p in result.values()))
        self.assertIn(problem, " ".join(evidence.load(self.fixture.root / f"Evidence/{COLUMN}.json")["problems"]["run"]))

    def test_complete_run_qualifies(self):
        result = self.fixture.build()
        self.assertEqual({p["state"] for p in result.values()}, {"qualified"}, result)
        self.assertEqual(evidence.stale(self.fixture.root), [])

    # Export
    def test_empty_font_list(self):
        self.fixture.drawing()["pdf"]["fonts"] = []
        self.only("export/standard")

    def test_other_face(self):
        self.fixture.drawing(context="midnight")["pdf"]["fonts"].append({"name": "AAAAAC+Helvetica", "embedded": True, "programBytes": 10})
        self.only("export/midnight")

    def test_font_without_program(self):
        self.fixture.drawing()["pdf"]["fonts"][0]["programBytes"] = 0
        self.only("export/standard")

    def test_lost_text(self):
        self.fixture.drawing()["pdf"]["text"] = "Research"
        self.only("export/standard")

    def test_text_as_picture(self):
        self.fixture.drawing()["pdf"]["rasters"] = [{"width": 480, "height": 270}]
        self.only("export/standard")

    def test_host_images_are_the_only_exception(self):
        self.fixture.drawing(IMAGES)["pdf"]["rasters"] = [{"width": 96, "height": 96}] * 2
        self.assertEqual(self.fixture.build()[IMAGES]["state"], "qualified")
        self.fixture.drawing(IMAGES)["pdf"]["rasters"] *= 2
        self.only("export/standard", IMAGES)

    # Rendering
    def test_missing_theme(self):
        self.fixture.report["entries"] = [e for e in self.fixture.report["entries"] if (e["selector"], e["context"]) != (COLUMN, "editorial")]
        self.only("rendering/editorial")

    def test_failed_drawing(self):
        entry = next(e for e in self.fixture.report["entries"] if e["selector"] == COLUMN)
        entry.pop("drawing")
        entry["failure"] = "paletteOverflow"
        self.only("rendering/standard")

    def test_missing_file(self):
        (self.fixture.run / "render" / COLUMN / "standard.pdf").unlink()
        self.only("export/standard")

    def test_file_of_another_run(self):
        (self.fixture.run / "render" / COLUMN / "standard.png").write_bytes(b"other")
        self.only("rendering/standard")

    def test_drawn_twice(self):
        self.fixture.report["entries"].append(copy.deepcopy(self.fixture.report["entries"][0]))
        self.only("rendering/standard", self.fixture.report["entries"][0]["selector"])

    def test_cut_content(self):
        self.fixture.drawing()["edgePixels"] = 3
        self.only("rendering/standard")

    def test_missing_face(self):
        self.fixture.report["faces"]["midnight"].pop()
        result = self.fixture.build()
        self.assertTrue(all(p["failed"] == ["style/midnight"] for p in result.values()))

    # Review
    def test_picture_changed_after_review(self):
        path = self.fixture.root / "Tests/Baselines" / COLUMN / "standard.png"
        path.write_bytes(b"new")
        next(l for l in self.fixture.lines["macOS"] if (l["check"], l["selector"], l.get("picture")) == ("baseline", COLUMN, "standard"))["sha256"] = evidence.file_digest(path)
        self.only("rendering/standard")

    def test_picture_without_review(self):
        self.fixture.review["profiles"][COLUMN]["images"].pop("editorial.png")
        self.only("rendering/editorial")

    # The default look
    def test_refined_picture_changed_after_review(self):
        path = self.fixture.root / "Tests/RefinedBaselines" / COLUMN / "refined-midnight.png"
        path.write_bytes(b"new")
        self.only("refined/midnight")
        next(l for l in self.fixture.lines["macOS"] if (l["check"], l.get("context")) == ("refined-picture", "midnight"))["sha256"] = evidence.file_digest(path)
        self.only("refined/midnight")

    def test_refined_picture_without_reference(self):
        """As in the run of 26 December: the references were missing, the test failed, and the evidence did not say so."""
        (self.fixture.root / "Tests/RefinedBaselines" / COLUMN / "refined-standard.png").unlink()
        self.fixture.review["profiles"][COLUMN]["refined"].pop("refined-standard.png")
        line = next(l for l in self.fixture.lines["macOS"] if (l["check"], l.get("context")) == ("refined-picture", "standard"))
        line.update(passed=False, file=None, sha256=None)
        self.only("refined/standard")

    def test_refined_picture_of_the_older_system(self):
        folder, own = self.fixture.root / "Tests/RefinedBaselines" / COLUMN, "refined-midnight.macOS-27.0.png"
        (folder / own).write_bytes(b"own")
        line = next(l for l in self.fixture.lines["macOS"] if (l["check"], l.get("context")) == ("refined-picture", "midnight"))
        line.update(file=own, sha256=evidence.file_digest(folder / own))
        self.only("refined/midnight")
        self.fixture.review["profiles"][COLUMN]["refined"][own] = evidence.file_digest(folder / own)
        self.assertEqual(self.fixture.build()[COLUMN]["state"], "qualified")
        self.assertEqual(evidence.stale(self.fixture.root), [])
        (folder / "refined-midnight.png").write_bytes(b"new")
        self.assertIn("a picture of the default look has changed", " ".join(evidence.stale(self.fixture.root)))

    def test_default_look_missing_in_the_simulator(self):
        self.fixture.lines["iOS simulator"] = [l for l in self.fixture.lines["iOS simulator"] if (l["check"], l["selector"]) != ("contract-draws", COLUMN)]
        self.only("refinedIOS")

    # Tests on both targets
    def test_failed_and_missing_results(self):
        for target, check, name in (("macOS", "accessibility-tree", "accessibility"), ("iOS simulator", "selection", "accessibility"),
                                    ("iOS simulator", "draws", "renderingIOS/standard"), ("macOS", "pdf-picture", "export/standard"),
                                    ("macOS", "refined", "refined/standard"), ("macOS", "refined-picture", "refined/standard")):
            for change in ("fail", "drop", "double"):
                with self.subTest(target=target, check=check, change=change):
                    lines = self.fixture.lines[target]
                    index = next(i for i, l in enumerate(lines) if (l["check"], l["selector"]) == (check, COLUMN))
                    before = copy.deepcopy(lines)
                    if change == "fail":
                        lines[index]["passed"] = False
                    elif change == "drop":
                        lines.pop(index)
                    else:
                        lines.append(dict(lines[index]))
                    self.only(name)
                    lines[:] = before

    # The run as a whole
    def test_other_sources(self):
        (self.fixture.root / "Sources/ChartGraphicsCore/Plan.swift").write_text("changed", encoding="utf-8")
        self.everything("other sources")

    def test_failed_step(self):
        """Some tests write no line of their own, so a run that failed anywhere gives no evidence."""
        self.fixture.source.pop("passed")
        self.everything("not every test of the run has passed")

    def test_other_renderer(self):
        self.fixture.lines["iOS simulator"][0]["rendererVersion"] = "0"
        self.everything("another rendererVersion")

    def test_missing_target(self):
        self.fixture.lines["iOS simulator"].clear()
        result = self.fixture.build()
        self.assertEqual({p["state"] for p in result.values()}, {"preview"})

    def test_no_run_at_all(self):
        self.fixture.build()
        shutil.rmtree(self.fixture.run)
        self.fixture.run.mkdir()
        summary, _ = evidence.build(self.fixture.root, self.fixture.run, "test")
        self.assertEqual({p["state"] for p in summary}, {"planned"})

    # Content
    def test_wrong_chart_with_the_right_number_of_items(self):
        path = self.fixture.run / "render" / COLUMN / "plan.json"
        plan = evidence.load(path)
        bars = next(l["bars"]["_0"] for l in plan["panels"][0]["layers"] if "bars" in l)
        bars[0]["end"], bars[1]["end"] = bars[1]["end"], bars[0]["end"]
        path.write_text(json.dumps(plan), encoding="utf-8")
        self.only("semantics")

    def test_plan_of_another_profile(self):
        shutil.copy(self.fixture.run / "render" / IMAGES / "plan.json", self.fixture.run / "render" / COLUMN / "plan.json")
        self.only("semantics")

    def test_spoken_data(self):
        path = self.fixture.run / "render" / COLUMN / "plan.json"
        good = evidence.load(path)

        def swapped(plan):
            a, b = plan["items"][:2]
            a["value"], b["value"] = b["value"], a["value"]

        changes = {
            "no items": lambda p: p["items"].clear(),
            "swapped values": swapped,
            "no unit": lambda p: p.update(summary=p["summary"].replace("count", "")),
            "table in another order": lambda p: p["table"]["rows"].reverse(),
            "table without a row": lambda p: p["table"]["rows"].pop(),
        }
        for name, change in changes.items():
            with self.subTest(name):
                plan = copy.deepcopy(good)
                change(plan)
                path.write_text(json.dumps(plan), encoding="utf-8")
                self.only("accessibility")

    # Without a new run
    def test_stale_evidence_is_noticed(self):
        self.fixture.build()
        root = self.fixture.root
        picture = root / "Tests/Baselines" / COLUMN / "standard.png"
        before = picture.read_bytes()
        picture.write_bytes(b"new")
        self.assertIn("standard.png has changed", " ".join(evidence.stale(root)))
        picture.write_bytes(before)
        refined = root / "Tests/RefinedBaselines" / COLUMN / "refined-standard.png"
        before = refined.read_bytes()
        refined.write_bytes(b"new")
        self.assertIn("a picture of the default look has changed", " ".join(evidence.stale(root)))
        refined.write_bytes(before)
        self.assertEqual(evidence.stale(root), [])
        path = root / "Sources/ChartGraphicsCore/Examples.json"
        examples = evidence.load(path)
        examples[COLUMN]["data"][0]["value"] = 99
        path.write_text(json.dumps(examples), encoding="utf-8")
        self.assertIn("the example has changed", " ".join(evidence.stale(root)))
        (root / "Evidence" / f"{IMAGES}.json").unlink()
        self.assertIn(f"{IMAGES}: no evidence", evidence.stale(root))


class DamagedPlans(unittest.TestCase):
    """Take any data mark away, or move it by three percent, and the comparison with the input has to notice."""
    DECORATION = ("ring", "spoke", "grid", "halo", "chance", "equality", "start", "cap", "capacity", "link", "branch", "group", "sample", "station", "target")
    # Only one corner of an outline moves here, which leaves its size and direction as they are, or a dot without a fixed place.
    SMALL = {"graphs/network/arc-network", "keyed-measures/polar-area/radial-rose-area", "sample-populations/directional/directional-frequency-rose",
             "trees/hierarchy-layout/weighted-packed-containment", "keyed-measures/unit-subset/count-proportion-unit-strip"}

    def setUp(self):
        self.plans = plans(Path(os.environ["CHART_PLANS"]) if "CHART_PLANS" in os.environ else PLANS)
        self.assertGreaterEqual(len(self.plans), 130 if "CHART_PLANS" in os.environ else 5)

    def test_untouched(self):
        for selector, plan in self.plans.items():
            with self.subTest(selector):
                self.assertEqual(semantics.drawn(CONTRACTS[selector], plan) + semantics.spoken(CONTRACTS[selector], plan), [])

    def test_damaged(self):
        tried = 0
        for selector, plan in self.plans.items():
            for p, panel in enumerate(plan["panels"]):
                for l, layer in enumerate(panel["layers"]):
                    kind = next(iter(layer))
                    for i, mark in enumerate(layer[kind]["_0"]):
                        if kind in ("rules", "labels") or mark.get("id", "").startswith(self.DECORATION):
                            continue
                        for damage in (self.remove, self.move):
                            damaged = copy.deepcopy(plan)
                            if damage(damaged["panels"][p]["layers"][l][kind]["_0"], i) is False or (damage == self.move and selector in self.SMALL):
                                continue
                            tried += 1
                            with self.subTest(selector=selector, mark=mark.get("id"), damage=damage.__name__):
                                self.assertNotEqual(semantics.drawn(CONTRACTS[selector], damaged), [])
        self.assertGreater(tried, 20)

    @staticmethod
    def remove(marks, index):
        marks.pop(index)

    @staticmethod
    def move(marks, index):
        def moved(value):
            return value * 1.03 + 0.01

        mark = marks[index]
        for field in ("end", "y2"):
            if field in mark:
                mark[field] = moved(mark[field])
                return True
        for field in ("points", "samples", "steps"):
            if field in mark:
                first = mark[field][0]
                first = next(iter(first.values()))["_0"] if field == "steps" else first
                side = "y" if "y" in first else "high"
                first[side] = moved(first[side])
                return True
        for field in ("y", "x", "toY"):
            if isinstance(mark.get(field), dict) and "number" in mark[field]:
                mark[field]["number"]["_0"] = moved(mark[field]["number"]["_0"])
                return True
            if isinstance(mark.get(field), (int, float)):
                mark[field] = moved(mark[field])
                return True
        return False


if __name__ == "__main__":
    unittest.main()
