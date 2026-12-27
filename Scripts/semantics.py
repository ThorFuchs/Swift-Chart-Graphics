"""What a chart has to show, worked out again from its input.

Nothing here comes from the Swift planner. `drawn` compares the marks of a plan with positions derived from the contract
example, `spoken` compares the summary, the items and the table. Both return a list of problems; an empty list passes."""
from collections import defaultdict
from datetime import date
from decimal import Decimal
import json
import math
import re
import statistics


def close(a, b):
    return isinstance(a, (int, float)) and isinstance(b, (int, float)) and abs(a - b) <= 1e-6 * max(1, abs(b))


def number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool)


# MARK: Reading a plan

def unwrap(value):
    """`{"number": {"_0": 3}}` is 3, `{"category": {"_0": "A"}}` is "A"."""
    if isinstance(value, dict) and len(value) == 1:
        inner = next(iter(value.values()))
        if isinstance(inner, dict) and set(inner) == {"_0"}:
            return inner["_0"]
    return value


def outline(steps):
    points = [next(iter(step.values())).get("_0") for step in steps]
    return opened([(p["x"], p["y"]) for p in points if p])


def opened(path):
    # A curve that ends where it began would count its first point twice.
    return path[:-1] if len(path) > 3 and all(map(close, path[0], path[-1])) else path


def bearing(x, y):
    """Degrees clockwise from the top."""
    return math.degrees(math.atan2(x, y)) % 360


def second_scale(axis):
    """The function from the height of a mark to its value on the scale at the right, read from two labels there."""
    def value(tick):
        return float(tick["label"].replace("\u2212", "-").removesuffix(" %"))
    low, high = axis["ticks"][0], axis["ticks"][-1]
    unit = (value(high) - value(low)) / (high["value"] - low["value"])
    return lambda y: value(low) + (y - low["value"]) * unit


def around(radius, degrees):
    return radius * math.sin(math.radians(degrees)), radius * math.cos(math.radians(degrees))


class Marks(list):
    """The marks of a plan with the derived sizes that a reader sees. Every vertex of a line or an area is one mark."""

    def __init__(self, plan):
        super().__init__()
        self.plan = plan
        # The same colour may be thinner in an area than in its key, so the role alone names the series.
        names = {}
        for entry in plan["legend"]:
            names.setdefault(json.dumps(entry["paint"]["role"], sort_keys=True), entry["label"])
        scale = plan.get("colorScale")

        def look(paint, mark):
            if not paint:
                return
            name = names.get(json.dumps(paint["role"], sort_keys=True))
            if name:
                mark["series"] = name
            role = paint["role"]
            if scale and "sequential" in role:
                t = role["sequential"]["_0"]
                if scale["logarithmic"]:
                    mark["value"] = scale["lower"] * (scale["upper"] / scale["lower"]) ** t
                else:
                    mark["value"] = scale["lower"] + t * (scale["upper"] - scale["lower"])
            if scale and "diverging" in role:
                mark["value"] = role["diverging"]["_0"] * max(abs(scale["lower"]), abs(scale["upper"]))

        for index, panel in enumerate(plan["panels"]):
            for side in ("x", "y"):
                axis = panel[side]
                for tick in axis["ticks"]:
                    self.append({"kind": "tick", "panel": index, "axis": side, "at": tick["value"], "text": tick["label"], "id": ""})
            begin = len(self)
            for layer in panel["layers"]:
                kind, body = next(iter(layer.items()))
                for raw in body["_0"]:
                    base = {"kind": kind[:-1], "panel": index, "title": panel.get("title"), "id": raw.get("id", ""), "name": raw.get("id", "").split("#")[0]}
                    for key, value in raw.items():
                        if key not in ("points", "samples", "steps", "paint", "fill", "line", "stroke", "id"):
                            base[key] = unwrap(value)
                    for key in ("paint", "line", "fill"):
                        look(raw.get(key), base)
                    if "stroke" in raw and raw["stroke"].get("width") is not None:
                        base["width"] = raw["stroke"]["width"]
                    for a, b, middle, extent in (("x1", "x2", "cx", "dx"), ("y1", "y2", "cy", "dy")):
                        if a in base:
                            base[middle], base[extent] = (base[a] + base[b]) / 2, base[b] - base[a]
                    if "steps" in raw:
                        path = outline(raw["steps"])
                        base["path"] = path
                        xs, ys = [p[0] for p in path], [p[1] for p in path]
                        base["cx"], base["dx"] = (min(xs) + max(xs)) / 2, max(xs) - min(xs)
                        base["cy"], base["dy"] = (min(ys) + max(ys)) / 2, max(ys) - min(ys)
                        base["reach"] = max(math.hypot(*p) for p in path)
                        base["bearing"] = bearing(sum(xs), sum(ys))
                    elif number(base.get("x")) and number(base.get("y")):
                        base["reach"], base["bearing"] = math.hypot(base["x"], base["y"]), bearing(base["x"], base["y"])
                    if kind == "lines":
                        self += [dict(base, kind="vertex", x=p["x"], y=p["y"]) for p in raw["points"]]
                    elif kind == "areas":
                        self += [dict(base, kind="sample", x=s["x"], low=s["low"], high=s["high"], height=s["high"] - s["low"]) for s in raw["samples"]]
                    else:
                        self.append(base)
            if panel.get("trailing"):
                right = second_scale(panel["trailing"])
                for mark in self[begin:]:
                    mark.update({"right" + field: right(mark[field]) for field in ("y", "start", "end") if number(mark.get(field))})
        # Sizes relative to the largest data mark of the same kind.
        for field in ("reach", "radius", "height", "width"):
            groups = defaultdict(list)
            for mark in self:
                if number(mark.get(field)) and self.is_data(mark):
                    groups[mark["kind"]].append(mark)
            for marks in groups.values():
                top = max(m[field] for m in marks)
                for mark in marks:
                    mark["rel" + field] = mark[field] / top if top else 0

    @staticmethod
    def is_data(mark):
        return not re.match(r"(ring|spoke|grid|halo|chance|equality)", mark["id"])

    def find(self, kind, **fields):
        return [m for m in self if m["kind"] == kind and self.is_data(m) and all(same(m.get(k), v, k == "bearing") for k, v in fields.items())]


def same(found, wanted, turn=False):
    if turn and number(found):
        return abs((found - wanted + 180) % 360 - 180) < 1e-6
    if isinstance(wanted, list):
        return isinstance(found, list) and len(found) == len(wanted) and all(close(a, c) and close(b, d) for (a, b), (c, d) in zip(found, wanted))
    if number(wanted):
        return close(found, wanted)
    return found == wanted


def fact(kind, **fields):
    return (kind, fields)


# MARK: Rules. Each takes the rows and the context and gives the marks that have to be there.

RULES = {}


def rule(*selectors):
    def keep(function):
        for selector in selectors:
            RULES[selector] = function
        return function
    return keep


def grouped(rows, key):
    groups = {}
    for row in rows:
        groups.setdefault(row[key], []).append(row)
    return groups


def shares(rows, key, value="value"):
    """Every row with the start and the end of its part of its group."""
    for name, members in grouped(rows, key).items():
        total, sofar = sum(r[value] for r in members), 0
        for row in members:
            yield row, sofar / total, (sofar + row[value]) / total
            sofar += row[value]


def days(text):
    return (date.fromisoformat(text) - date(1970, 1, 1)).days


def signed(value):
    return ("+" if value > 0 else "\u2212" if value < 0 else "") + f"{abs(value):g}"


def each(*facts):
    """One or more marks for every row. A mark is `(kind, {field of the mark: field of the row or function})`."""
    def make(rows, context):
        return [fact(kind, **{k: (v(r) if callable(v) else r[v]) for k, v in fields.items()}) for r in rows for kind, fields in facts]
    return make


def zero(row):
    return 0


def table(entries):
    RULES.update(entries)


COLUMN = {"category": "category", "start": zero, "end": "value"}
XY = {"x": "x", "y": "y"}
BIN = {"x1": "lo", "x2": "hi", "y1": zero}
table({
    "fields/function-curve/sampled-function-curve": each(("vertex", {"x": "x", "y": "value"}), ("point", {"x": "x", "y": "value"})),
    "fields/vector-field/vector-field": each(
        ("arrow", {"fromX": "x", "fromY": "y", "toX": lambda r: r["x"] + r["u"], "toY": lambda r: r["y"] + r["v"]}), ("point", XY)),
    "indexed-grids/heatmap-records/categorical-heatmap": each(("cell", {"x": "column", "y": "row", "value": "value"})),
    "indexed-grids/raster-grid/continuous-grid-heatmap": each(("block", {k: k for k in ("x1", "x2", "y1", "y2", "value")})),
    "indexed-grids/heatmap-records/correlation-matrix": each(
        ("cell", {"x": "column", "y": "row", "value": "correlation"}),
        ("label", {"x": "column", "y": "row", "text": lambda r: f"{r['correlation']:g}".replace("-", "\u2212")})),
    "indexed-series/area/faceted-area-series": each(
        ("sample", {"title": "panel", "x": "x", "low": zero, "high": "y"}), ("vertex", {"title": "panel", **XY}), ("point", {"title": "panel", **XY})),
    "indexed-series/line/faceted-series": each(("vertex", {"title": "panel", **XY}), ("point", {"title": "panel", **XY})),
    "multivariate-observations/scatter/faceted-scatter": each(("point", {"title": "panel", **XY})),
    "indexed-series/area/overlapping-area-series": each(
        ("sample", {"series": "series", "x": "x", "low": zero, "high": "value"}), ("vertex", {"series": "series", "x": "x", "y": "value"})),
    "indexed-series/area/rank-ribbon": each(("sample", {"series": "series", "x": "x", "low": "lower", "high": "upper"})),
    "indexed-series/area/zero-baseline-area": each(("sample", {"x": "x", "low": zero, "high": "y"}), ("vertex", XY), ("point", XY)),
    "indexed-series/bar/ordinal-period-column": each(("bar", {"category": "period", "start": zero, "end": "value"})),
    "indexed-series/difference/interval-range-series": each(
        ("sample", {"x": "x", "low": "lower", "high": "upper"}), ("rule", {"at": "x", "from": "lower", "to": "upper"})),
    "indexed-series/index/relative-index-line": each(
        ("vertex", {"series": "series", "x": "x", "y": "index"}), ("point", {"series": "series", "x": "x", "y": "index"})),
    "indexed-series/line/numeric-line": each(("vertex", XY), ("point", XY)),
    "indexed-series/line/numeric-multiseries-line": each(("vertex", {"series": "series", **XY}), ("point", {"series": "series", **XY})),
    "indexed-series/timeline/ordered-event-timeline": each(
        ("point", {"x": "index", "y": "index"}), ("label", {"text": "label", "x": "index"}), ("rule", {"at": "index", "from": zero, "to": "index"})),
    "indexed-series/timeline/route-time-diagram": each(
        ("vertex", {"series": "trip", "x": "minute", "y": "distance"}), ("point", {"series": "trip", "x": "minute", "y": "distance"})),
    "keyed-measures/bar/diverging-bar": each(("bar", COLUMN)),
    "keyed-measures/bar/faceted-category-column": each(("bar", {"title": "panel", **COLUMN})),
    "keyed-measures/bar/vertical-category-column": each(("bar", COLUMN)),
    "keyed-measures/bar/grouped-column": each(("bar", {"series": "segment", "dodge": "segment", **COLUMN})),
    "keyed-measures/bar/overlapping-category-bars": each(("bar", {"series": "group", **COLUMN})),
    # One loss and one gain in every bar, so both begin at zero.
    "keyed-measures/bar/diverging-stacked-bar": each(("bar", {"series": "component", **COLUMN})),
    "keyed-measures/dot/category-dot": each(("point", {"x": "value", "y": "category"})),
    "keyed-measures/dot/lollipop-comparison": each(
        ("point", {"x": "category", "y": "value"}), ("rule", {"at": "category", "from": zero, "to": "value"})),
    "multivariate-observations/parallel-coordinates/parallel-coordinate-profile": each(
        ("vertex", {"series": "entity", "x": "axis", "y": "normalized"}), ("point", {"series": "entity", "x": "axis", "y": "normalized"})),
    "multivariate-observations/scatter/diverging-color-scatter": each(("point", {"value": "deviation", **XY})),
    "multivariate-observations/scatter/grouped-scatter": each(("point", {"series": "group", **XY})),
    "multivariate-observations/scatter/image-scatter": each(("image", {"asset": "asset", **XY})),
    "multivariate-observations/scatter/text-scatter": each(("label", {"text": "label", **XY})),
    "multivariate-observations/scatter/xy-scatter": each(("point", XY)),
    "sample-populations/density/overlapping-density-curves": each(
        ("sample", {"series": "series", "x": "x", "low": zero, "high": "density"}), ("vertex", {"series": "series", "x": "x", "y": "density"})),
    "sample-populations/dot/ordinal-strip-plot": each(("point", {"x": "category", "y": "value"})),
    "sample-populations/histogram/prebinned-frequency": each(("block", {"x1": "lower", "x2": "upper", "y1": zero, "y2": "count"})),
    "sample-populations/histogram/repeated-histograms": each(("block", {"title": "group", "y2": "count", **BIN})),
})


def outlined(value):
    """Overlapping histograms: filled bins, and one outline per group so that no group hides the other."""
    return lambda rows, context: [f for r in rows for f in (
        fact("block", series=r["group"], x1=r["lo"], x2=r["hi"], y1=0, y2=r[value]),
        fact("vertex", series=r["group"], x=r["lo"], y=r[value]), fact("vertex", series=r["group"], x=r["hi"], y=r[value]))]


RULES["sample-populations/histogram/overlapping-frequency-histogram"] = outlined("count")
RULES["sample-populations/histogram/relative-frequency-histogram"] = outlined("fraction")


def stacked(kind, key, series, value, place):
    """Every part begins where the one before ends."""
    def make(rows, context):
        out = []
        for members in grouped(rows, key).values():
            sofar = 0
            for row in members:
                low, sofar = sofar, sofar + row[value]
                out.append(fact(kind, series=row[series], **place(row, low, sofar)))
        return out
    return make


RULES["keyed-measures/bar/stacked-absolute-column"] = stacked("bar", "category", "segment", "value", lambda r, a, b: {"category": r["category"], "start": a, "end": b})
RULES["keyed-measures/bar/horizontal-stacked-composition"] = stacked("bar", "category", "component", "value", lambda r, a, b: {"category": r["category"], "start": a, "end": b})
RULES["indexed-series/area/stacked-absolute-area"] = stacked("sample", "x", "series", "value", lambda r, a, b: {"x": r["x"], "low": a, "high": b})
RULES["sample-populations/histogram/stacked-frequency-histogram"] = stacked(
    "block", "lo", "component", "count", lambda r, a, b: {"x1": r["lo"], "x2": r["hi"], "y1": a, "y2": b})


@rule("indexed-series/area/streamgraph")
def _(rows, context):
    out = []
    for x, members in grouped(rows, "x").items():
        sofar = -sum(r["value"] for r in members) / 2
        for r in members:
            out.append(fact("sample", series=r["series"], x=x, low=sofar, high=sofar + r["value"]))
            sofar += r["value"]
    return out


@rule("indexed-series/difference/difference-area")
def _(rows, context):
    out = [f for r in rows for f in (fact("vertex", id="actual", x=r["x"], y=r["actual"]), fact("vertex", id="reference", x=r["x"], y=r["reference"]),
                                     fact("sample", x=r["x"], low=min(r["actual"], r["reference"]), high=max(r["actual"], r["reference"]),
                                          series="Above reference" if r["actual"] > r["reference"] else "Below reference"))]
    # The area is empty where the two curves cross.
    for a, b in zip(rows, rows[1:]):
        before, after = a["actual"] - a["reference"], b["actual"] - b["reference"]
        if before * after < 0:
            t = before / (before - after)
            y = a["actual"] + t * (b["actual"] - a["actual"])
            x = a["x"] + t * (b["x"] - a["x"])
            out += [fact("sample", x=x, low=y, high=y, series=side) for side in ("Above reference", "Below reference")]
    return out


@rule("fields/tessellation/group-convex-hull")
def _(rows, context):
    # All three points of each example group are corners of its hull.
    return [fact("point", series=r["group"], x=r["x"], y=r["y"]) for r in rows] + [
        fact("shape", series=name, path=[(r["x"], r["y"]) for r in members]) for name, members in grouped(rows, "group").items()]


@rule("sample-populations/density/violin-density")
def _(rows, context):
    # Both sides of the outline mirror the density. The widest place takes 0.42 of the band.
    top, groups = max(r["density"] for r in rows), list(grouped(rows, "group").items())
    out = []
    for i, (name, members) in enumerate(groups):
        side = [(i + 0.42 * r["density"] / top, r["x"]) for r in members]
        out.append(fact("shape", id=name, path=opened(side + [(2 * i - x, y) for x, y in reversed(side)])))
    return out


@rule("indexed-grids/matrix-of-views/matrix-of-views")
def _(rows, context):
    return [f for i, r in enumerate(rows) for x, y in enumerate(r["values"]) for f in (fact("vertex", panel=i, x=x, y=y), fact("point", panel=i, x=x, y=y))]


@rule("graphs/network/weighted-adjacency-matrix")
def _(rows, context):
    # A weight of zero is no edge, so its cell has no colour of the scale and no number.
    return [fact("cell", x=r["target"], y=r["source"], value=r["weight"] or None) for r in rows] + [
        fact("label", x=r["target"], y=r["source"], text=f"{r['weight']:g}") for r in rows if r["weight"]]


@rule("keyed-measures/dot/category-change-arrow")
def _(rows, context):
    out = []
    for r in rows:
        change = r["after"] - r["before"]
        out += [fact("point", y=r["category"], x=r["before"]), fact("label", y=r["category"], text=signed(change))]
        if change:
            out.append(fact("arrow", fromX=r["before"], fromY=r["category"], toX=r["after"], toY=r["category"]))
    return out


@rule("keyed-measures/dot/category-range-comparison")
def _(rows, context):
    return [fact("point", series=r["measure"], y=r["category"], x=r["value"]) for r in rows] + [
        fact("rule", at=name, **{"from": min(r["value"] for r in members), "to": max(r["value"] for r in members)}) for name, members in grouped(rows, "category").items()]


@rule("multivariate-observations/scatter/bounded-observation-zones")
def _(rows, context):
    x1, y1, x2, y2 = context["zone"]
    return [fact("point", x=r["x"], y=r["y"], series="Inside" if x1 <= r["x"] <= x2 and y1 <= r["y"] <= y2 else "Outside") for r in rows] + [
        fact("block", x1=x1, x2=x2, y1=y1, y2=y2)]


@rule("multivariate-observations/scatter/quadrant-reference-scatter")
def _(rows, context):
    return [fact("point", series=r["group"], x=r["x"], y=r["y"]) for r in rows] + [
        fact("rule", at=float(context["xReference"]), direction="vertical"), fact("rule", at=float(context["yReference"]), direction="horizontal")]


def steps(points, **who):
    """A step function holds its value until the next threshold."""
    out = []
    for (x, y), after in zip(points, points[1:] + [None]):
        out += [fact("point", x=x, y=y, **who), fact("vertex", x=x, y=y, **who)]
        if after:
            out.append(fact("vertex", x=after[0], y=y, **who))
    return out


@rule("sample-populations/histogram/cumulative-distribution")
def _(rows, context):
    return steps([(r["threshold"], r["fraction"]) for r in rows])


@rule("sample-populations/histogram/empirical-cdf")
def _(rows, context):
    out = []
    for name, members in grouped(rows, "group").items():
        values = [r["value"] for r in members]
        points = [(v, sum(w <= v for w in values) / len(values)) for v in sorted(set(values))]
        out += [fact("vertex", series=name, x=points[0][0], y=0)] + steps(points, series=name)
    return out


@rule("keyed-measures/bar/horizontal-stacked-proportion", "keyed-measures/bar/stacked-proportion-column")
def _(rows, context):
    part = "segment" if "segment" in rows[0] else "component"
    return [fact("bar", category=r["category"], start=a, end=b, series=r[part]) for r, a, b in shares(rows, "category")]


@rule("keyed-measures/bullet/target-bullet")
def _(rows, context):
    return [f for r in rows for f in (fact("bar", category=r["category"], start=0, end=r["capacity"]),
                                      fact("bar", category=r["category"], start=0, end=r["actual"]),
                                      fact("cell", y=r["category"], x=r["target"]))]


@rule("keyed-measures/composition/concentric-ring-composition")
def _(rows, context):
    rings = context["ringOrder"].split(",")
    inner = [0.3, 0.65]
    return [fact("sector", start=a, end=b, series=r["category"], inner=inner[rings.index(r["ring"])]) for r, a, b in shares(rows, "ring")]


@rule("keyed-measures/composition/radial-part-to-whole")
def _(rows, context):
    whole = [dict(r, all=0) for r in rows]
    return [fact("sector", start=a, end=b, series=r["category"]) for r, a, b in shares(whole, "all")]


def interval(name):
    return lambda rows, context: [f for r in rows for f in (
        fact("rule", at=name(r), **{"from": r["lower"], "to": r["upper"]}), fact("point", x=r["estimate"], y=name(r)))]


RULES["sample-populations/estimate-interval/forest-effect-interval"] = interval(lambda r: f"Group {r['groupID']}")
RULES["sample-populations/estimate-interval/point-interval-estimate"] = interval(lambda r: f"Group {r['groupID']}")


@rule("keyed-measures/marimekko/marimekko")
def _(rows, context):
    return [f for r in rows for f in (fact("block", x1=r["x1"], x2=r["x2"], y1=r["y1"], y2=r["y2"], series=r["component"]),
                                      fact("tick", axis="x", at=(r["x1"] + r["x2"]) / 2, text=f"{r['group']} {(r['x2'] - r['x1']) * 100:g} %"))]


@rule("sample-populations/directional/directional-frequency-rose")
def _(rows, context):
    top = max(r["weight"] for r in rows)
    return [fact("shape", relreach=r["weight"] / top, bearing=(r["startDeg"] + r["endDeg"]) / 2) for r in rows]


@rule("keyed-measures/polar-area/radial-rose-area")
def _(rows, context):
    top = max(r["value"] for r in rows)
    return [f for r in rows for f in (fact("shape", relreach=math.sqrt(r["value"] / top), bearing=r["sector"] * 360 / len(rows)),
                                      fact("label", text=r["category"], bearing=r["sector"] * 360 / len(rows)))]


@rule("keyed-measures/seat-layout/semicircular-seat-map")
def _(rows, context):
    return [fact("shape", cx=r["x"], cy=r["y"], series=r["group"]) for r in rows]


@rule("keyed-measures/unit/isotype-unit")
def _(rows, context):
    return [fact("point", x=r["position"] + 0.5, y=r["category"]) for r in rows]


@rule("keyed-measures/unit/waffle-composition")
def _(rows, context):
    return [fact("block", cx=r["column"], cy=-r["row"], series=r["component"]) for r in rows]


@rule("indexed-grids/seat-grid/seat-grid")
def _(rows, context):
    return [fact("block", cx=r["column"], cy=-r["row"], series=r["state"]) for r in rows]


@rule("fields/tile-map/tile-grid-map")
def _(rows, context):
    return [f for r in rows for f in (fact("block", cx=r["column"], cy=-r["row"], value=r["value"]),
                                      fact("label", x=r["column"], y=-r["row"], text=r["region"]))]


@rule("fields/field-raster/categorical-field-raster")
def _(rows, context):
    return [fact("block", cx=r["x"], cy=r["y"], series=r["class"]) for r in rows]


@rule("fields/field-raster/sampled-field-raster")
def _(rows, context):
    return [fact("block", cx=r["x"], cy=r["y"], value=r["value"]) for r in rows]


@rule("keyed-measures/unit-subset/count-proportion-unit-strip")
def _(rows, context):
    out, left = [], 0
    for i, r in enumerate(rows):
        out.append(fact("block", x1=left, x2=left + r["total"]))
        out.append(("count", lambda m, a=left, b=left + r["total"]: m["kind"] == "point" and a < m["x"] < b, r["positive"], f"units of {r['group']}"))
        left += r["total"]
    return out


@rule("sample-populations/box/grouped-sample-boxplot")
def _(rows, context):
    out = []
    for name, members in grouped(rows, "group").items():
        values = sorted(r["value"] for r in members)
        # Type 7 of Hyndman and Fan is the inclusive method.
        q1, median, q3 = statistics.quantiles(values, n=4, method="inclusive")
        reach = 1.5 * (q3 - q1)
        inside = [v for v in values if q1 - reach <= v <= q3 + reach]
        out += [fact("bar", category=name, start=q1, end=q3), fact("cell", x=name, y=median),
                fact("rule", at=name, **{"from": inside[0], "to": q1}), fact("rule", at=name, **{"from": q3, "to": inside[-1]})]
        out += [fact("point", x=name, y=v) for v in values if v not in inside]
        out.append(("count", lambda m, n=name: m["kind"] == "point" and m["x"] == n, len(values) - len(inside), f"outliers of {name}"))
    return out


@rule("sample-populations/box/prepared-boxplot")
def _(rows, context):
    return [f for r in rows for f in (fact("bar", category=r["group"], start=r["q1"], end=r["q3"]), fact("cell", x=r["group"], y=r["median"]),
                                      fact("rule", at=r["group"], **{"from": r["low"], "to": r["q1"]}),
                                      fact("rule", at=r["group"], **{"from": r["q3"], "to": r["high"]}))]


@rule("sample-populations/density/ridgeline-density")
def _(rows, context):
    top = max(r["density"] for r in rows)
    # The highest density takes 0.85 of the distance between two baselines.
    lane = {name: -i for i, name in enumerate(grouped(rows, "group"))}
    return [f for r in rows for f in (fact("sample", id=r["group"], x=r["x"], low=lane[r["group"]], relheight=r["density"] / top),
                                      fact("vertex", id=r["group"], x=r["x"], y=lane[r["group"]] + 0.85 * r["density"] / top))]


@rule("sample-populations/dot/grouped-strip-with-summary")
def _(rows, context):
    return [fact("point", x=r["group"], y=r["value"]) for r in rows] + [
        fact("cell", x=name, y=statistics.median(r["value"] for r in members)) for name, members in grouped(rows, "group").items()]


def band(center):
    return lambda rows, context: [f for r in rows for f in (
        fact("sample", x=r["x"], low=r["lower"], high=r["upper"]), fact("vertex", x=r["x"], y=r[center]), fact("point", x=r["x"], y=r[center]))]


RULES["sample-populations/estimate-interval/mean-error-band"] = band("estimate")
RULES["indexed-series/difference/forecast-interval-bands"] = band("estimate")
RULES["indexed-series/difference/line-with-band"] = band("center")


@rule("sample-populations/histogram/barcode-distribution")
def _(rows, context):
    groups = list(grouped(rows, "group"))
    return [f for r in rows for f in (
        fact("rule", at=r["value"], **{"from": -groups.index(r["group"]) - 0.38, "to": -groups.index(r["group"]) + 0.38}),
        fact("tick", axis="y", at=-groups.index(r["group"]), text=r["group"]))]


@rule("sample-populations/histogram/sample-frequency-histogram")
def _(rows, context):
    width, last = 10, 40
    return [fact("block", x1=low, x2=low + width, y1=0,
                 y2=sum(low <= r["value"] < low + width or r["value"] == low + width == last for r in rows)) for low in range(0, last, width)]


@rule("sample-populations/histogram/variable-width-density-histogram")
def _(rows, context):
    return [fact("block", x1=r["lo"], x2=r["hi"], y1=0, y2=r["mass"] / (r["hi"] - r["lo"])) for r in rows]


def curves(names, dotted, *fields):
    """Every curve has its own name in the legend, taken from the context where that says more."""
    return lambda rows, context: [
        fact(kind, x=r["x"], y=r[f], series=names(context)[f]) for r in rows for f in fields for kind in ("vertex", "point") if kind == "vertex" or f in dotted]


RULES["sample-populations/model-diagnostic/empirical-theoretical-density"] = curves(lambda c: {"empirical": c["estimator"], "reference": c["referenceModel"]}, ("empirical", "reference"), "empirical", "reference")
RULES["indexed-series/line/series-with-reference"] = curves(lambda c: {"actual": "Actual", "reference": "Reference: " + c["referenceMethod"]}, ("actual",), "actual", "reference")


@rule("sample-populations/quantile/quantile-quantile")
def _(rows, context):
    return [fact("point", x=r["x"], y=r["y"]) for r in rows]


def bubbles(size, x="x", y="y"):
    """The area carries the value, so the radius grows with its root."""
    return lambda rows, context: [fact("point", x=r[x], y=r[y], relradius=math.sqrt(r[size] / max(q[size] for q in rows))) for r in rows]


RULES["sample-populations/hexbin/rectangular-binned-bubble"] = bubbles("count")
RULES["multivariate-observations/scatter/proportional-area-bubble"] = bubbles("size")
RULES["indexed-grids/heatmap-records/ordinal-bubble-matrix"] = bubbles("magnitude", "column", "row")


@rule("sample-populations/dot/stacked-observation-dots")
def _(rows, context):
    return [fact("point", x=r["bin"], y=r["level"] + 0.5) for r in rows]


@rule("multivariate-observations/radar/radar-profile")
def _(rows, context):
    names = dict(part.split(": ") for part in context["axisOrder"].split("; "))
    outlines = [fact("shape", series=name, path=[around(r["value"], r["axis"] * 360 / len(names)) for r in members]) for name, members in grouped(rows, "series").items()]
    return outlines + [f for r in rows for f in (fact("point", reach=r["value"], bearing=r["axis"] * 360 / len(names), series=r["series"]),
                                      fact("label", text=names[str(r["axis"])], bearing=r["axis"] * 360 / len(names)))]


@rule("multivariate-observations/scatter/polar-position-scatter")
def _(rows, context):
    top = max(r["radius"] for r in rows)
    return [fact("point", relreach=r["radius"] / top, bearing=r["angle"]) for r in rows]


@rule("indexed-series/directional/directional-line-profile")
def _(rows, context):
    top = max(r["magnitude"] for r in rows)
    # The rings end at the next round number.
    limit = 10 ** math.ceil(math.log10(top))
    return [fact("point", relreach=r["magnitude"] / top, bearing=r["bearing"]) for r in rows] + [
        fact("shape", path=[around(r["magnitude"] / limit, r["bearing"]) for r in rows])]


@rule("multivariate-observations/ternary/ternary-composition")
def _(rows, context):
    # A is the upper corner, B the left one and C the right one.
    at = [(r["c"] + r["a"] / 2, r["a"] * math.sqrt(3) / 2) for r in rows]
    corners = [(0.5, math.sqrt(3) / 2), (0, 0), (1, 0)]
    return [fact("shape", path=corners)] + [f for r, (x, y) in zip(rows, at) for f in (fact("point", x=x, y=y), fact("label", text=r["id"], x=x, y=y))] + [
        fact("label", text=context["partA"], x=0.5, y=math.sqrt(3) / 2), fact("label", text=context["partB"], x=0, y=0), fact("label", text=context["partC"], x=1, y=0)]


@rule("multivariate-observations/vector-arrows/paired-displacement-arrows")
def _(rows, context):
    return [f for r in rows for f in (fact("arrow", fromX=r["x1"], fromY=r["y1"], toX=r["x2"], toY=r["y2"]), fact("label", text=r["id"], x=r["x1"], y=r["y1"]))]


@rule("indexed-series/area/stacked-proportion-area")
def _(rows, context):
    return [fact("sample", x=r["x"], low=a, high=b, series=r["series"]) for r, a, b in shares(rows, "x")]


@rule("indexed-series/bar/consecutive-period-change")
def _(rows, context):
    return [fact("bar", category=str(r["period"]), start=0, end=r["value"]) for r in rows] + [
        fact("label", text=signed(b["value"] - a["value"]), x=str(b["period"])) for a, b in zip(rows, rows[1:])]


@rule("indexed-series/bar/radial-seasonal-bars")
def _(rows, context):
    top, turn = max(r["value"] for r in rows), 360 / context["cycle"]
    # The bars start on a ring at a quarter of the radius.
    return [f for r in rows for f in (fact("shape", reach=0.25 + 0.75 * r["value"] / top, bearing=(r["phase"] - context["firstPhase"]) * turn),
                                      fact("label", text=str(r["phase"]), bearing=(r["phase"] - context["firstPhase"]) * turn))]


@rule("indexed-series/connected-scatter/connected-scatter")
def _(rows, context):
    order = sorted(rows, key=lambda r: r["order"])
    return [fact("shape", path=[(r["x"], r["y"]) for r in order])] + [fact("point", x=r["x"], y=r["y"]) for r in rows] + [
        fact("arrow", fromX=a["x"], fromY=a["y"], toX=b["x"], toY=b["y"]) for a, b in zip(order, order[1:])] + [
        fact("label", text=str(r["order"]), x=r["x"], y=r["y"]) for r in (order[0], order[-1])]


@rule("indexed-series/financial/ohlc-candlestick")
def _(rows, context):
    return [f for r in rows for f in (
        fact("rule", at=r["period"], **{"from": r["low"], "to": r["high"]}),
        fact("bar", category=r["period"], start=min(r["open"], r["close"]), end=max(r["open"], r["close"]), series="Close above open" if r["close"] >= r["open"] else "Close below open"))]


@rule("indexed-series/financial/renko-price-chart")
def _(rows, context):
    return [fact("block", cx=r["brick"], y1=min(r["open"], r["close"]), y2=max(r["open"], r["close"]), series="Rising" if r["close"] > r["open"] else "Falling") for r in rows]


@rule("indexed-series/funnel/ordered-stage-funnel")
def _(rows, context):
    return [f for i, r in enumerate(rows) for f in (fact("block", cx=0, dx=r["value"], cy=-i), fact("label", text=f"{r['value']:g}", y=-i),
                                                    fact("tick", axis="y", at=-i, text=r["stage"]))]


@rule("indexed-series/funnel/stage-funnel-comparison")
def _(rows, context):
    return [f for i, r in enumerate(rows) for f in (fact("block", cx=0, dx=r["value"], cy=-i), fact("shape", cx=0, dx=r["target"], cy=-i),
                                                    fact("tick", axis="y", at=-i, text=r["stage"]))]


@rule("indexed-series/line/cumulative-sum-line")
def _(rows, context):
    total, out = float(context["initialTotal"]), []
    for r in rows:
        total += r["delta"]
        out += [fact("vertex", x=r["step"], y=total), fact("point", x=r["step"], y=total)]
    return out


@rule("indexed-series/line/residual-over-time")
def _(rows, context):
    return [f for r in rows for f in (fact("point", x=r["x"], y=r["observed"] - r["fitted"]), fact("vertex", x=r["x"], y=r["observed"] - r["fitted"]))]


@rule("indexed-series/line/seasonal-cycle-plot")
def _(rows, context):
    seasons, periods = context["seasonOrder"].split(","), sorted({r["period"] for r in rows})
    step = 0.72 / (len(periods) - 1)
    return [f for r in rows for f in (*(fact(kind, x=seasons.index(r["season"]) - 0.36 + periods.index(r["period"]) * step, y=r["value"]) for kind in ("point", "vertex")),
                                      fact("tick", axis="x", at=seasons.index(r["season"]), text=r["season"]))]


@rule("indexed-series/line/weighted-series-path")
def _(rows, context):
    # The width of a segment belongs to the row where it starts.
    top = max(r["weight"] for r in rows[:-1])
    return [fact("point", x=r["x"], y=r["y"]) for r in rows] + [
        fact("shape", path=[(a["x"], a["y"]), (b["x"], b["y"])], relwidth=a["weight"] / top) for a, b in zip(rows, rows[1:])]


@rule("indexed-series/model-diagnostic/roc-curve")
def _(rows, context):
    order = sorted(rows, key=lambda r: r["order"])
    return [fact("point", x=r["fpr"], y=r["tpr"]) for r in rows] + [fact("shape", path=[(r["fpr"], r["tpr"]) for r in order])]


@rule("indexed-series/rank-change/rank-bump-series")
def _(rows, context):
    last = max(r["stage"] for r in rows)
    return [fact(kind, x=r["stage"], y=-r["rank"], name=r["entity"]) for r in rows for kind in ("point", "vertex")] + [
        fact("label", text=r["entity"], x=r["stage"], y=-r["rank"]) for r in rows if r["stage"] == last] + [
        fact("tick", axis="y", at=-r["rank"], text=str(r["rank"])) for r in rows]


@rule("indexed-series/rank-change/slope-comparison")
def _(rows, context):
    stages = context["stageOrder"].split(",")
    return [f for r in rows for f in (fact("vertex", id=r["entity"], x=stages.index(r["stage"]), y=r["value"]), fact("point", name=r["entity"], x=stages.index(r["stage"]), y=r["value"]),
                                      fact("label", text=r["entity"], x=stages.index(r["stage"]), y=r["value"]),
                                      fact("tick", axis="x", at=stages.index(r["stage"]), text=r["stage"]))]


@rule("indexed-series/rank-frames/ranked-bar-sequence")
def _(rows, context):
    # Without a parameter the last frame is drawn, the largest value first.
    last = max(r["frame"] for r in rows)
    shown = sorted((r for r in rows if r["frame"] == last), key=lambda r: (-r["value"], r["id"]))
    return [fact("bar", category=r["id"], start=0, end=r["value"]) for r in shown] + [("categories", [r["id"] for r in shown])]


@rule("indexed-series/signal-ridge/ordered-signal-ridgeline")
def _(rows, context):
    # Every lane has the same scale; its baseline lies 0.9 higher than the one before.
    return [fact("vertex", id=r["profile"], x=r["position"], y=r["amplitude"] + 0.9 * r["lane"]) for r in rows]


@rule("indexed-series/state-timing/state-timing-traces")
def _(rows, context):
    traces = list(grouped(rows, "trace"))
    return [f for r in rows for f in (fact("block", x1=r["start"], x2=r["end"], cy=-traces.index(r["trace"]), series=r["state"]),
                                      fact("tick", axis="y", at=-traces.index(r["trace"]), text=r["trace"]))]


@rule("indexed-grids/heatmap-records/diverging-value-stripes")
def _(rows, context):
    return [f for i, r in enumerate(rows) for f in (fact("block", x1=i, x2=i + 1, y1=0, y2=1, value=r["anomaly"]), fact("tick", axis="x", at=i + 0.5, text=r["period"]))]


@rule("indexed-series/timeline/interval-timeline")
def _(rows, context):
    return [f for i, r in enumerate(rows) for f in (fact("block", x1=days(r["start"]), x2=days(r["end"]), cy=-i), fact("tick", axis="y", at=-i, text=r["label"]))]


@rule("indexed-series/bar/temporal-period-column")
def _(rows, context):
    return [fact("block", x1=days(r["start"]), x2=days(r["end"]), y1=0, y2=r["value"]) for r in rows]


@rule("indexed-series/waterfall/waterfall-contributions")
def _(rows, context):
    kinds = {"total": lambda d: "Total", "change": lambda d: "Increase" if d > 0 else "Decrease"}
    return [f for r in rows for f in (
        fact("bar", category=r["step"], start=min(r["start"], r["end"]), end=max(r["start"], r["end"]), series=kinds[r["kind"]](r["end"] - r["start"])),
        fact("label", x=r["step"], text=f"{r['end']:g}" if r["kind"] == "total" else signed(r["end"] - r["start"])))] + [
        # On an axis of categories a number counts from the middle of the first one. A bar is 0.7 wide.
        fact("shape", cx=i + 0.5, cy=r["end"], dx=0.3, dy=0) for i, r in enumerate(rows[:-1])]


@rule("indexed-grids/heatmap-records/temporal-heatmap")
def _(rows, context):
    return [fact("cell", x=str(r["slot"]), y=r["period"], value=r["value"]) for r in rows]


@rule("trees/hierarchy-layout/weighted-packed-containment")
def _(rows, context):
    parents = {r["parent"] for r in rows}
    return [fact("shape", cx=r["x"], cy=-r["y"], dx=2 * r["r"], dy=2 * r["r"]) for r in rows] + [
        fact("label", text=f"{r['node']} {r['weight']:g}", x=r["x"], y=-r["y"]) for r in rows if r["node"] not in parents]


@rule("trees/hierarchy-layout/icicle")
def _(rows, context):
    return [f for r in rows for f in (fact("block", x1=r["x0"], x2=r["x1"], y1=-r["depth"] - 1, y2=-r["depth"]),
                                      fact("label", text=f"{r['node']} {r['weight']:g}", x=(r["x0"] + r["x1"]) / 2, y=-r["depth"] - 0.5))]


@rule("trees/hierarchy-layout/treemap")
def _(rows, context):
    parents = {r["parent"] for r in rows}
    return [fact("block", x1=r["x0"], x2=r["x1"], y1=-r["y1"], y2=-r["y0"]) for r in rows] + [
        fact("label", text=f"{r['node']} {r['weight']:g}", x=(r["x0"] + r["x1"]) / 2, y=-(r["y0"] + r["y1"]) / 2) for r in rows if r["node"] not in parents]


@rule("trees/tree/cluster-dendrogram")
def _(rows, context):
    return [f for r in rows for f in (fact("shape", path=[(r["x1"], r["y1"]), (r["x1"], r["y2"]), (r["x2"], r["y2"])]),
                                      fact("point", x=r["x2"], y=r["y2"]), fact("point", x=r["x1"], y=r["y1"]), fact("label", text=r["child"], x=r["x2"], y=r["y2"]))]


def node(name, x, y):
    return fact("point", x=x, y=y), fact("label", text=name, x=x, y=y)


@rule("graphs/network/arc-network")
def _(rows, context):
    # The arc is a half circle over the two nodes.
    return [f for r in rows for f in (fact("shape", cx=(r["a"] + r["b"]) / 2, dx=abs(r["b"] - r["a"]), dy=abs(r["b"] - r["a"]) / 2),
                                      *node(r["source"], r["a"], 0), *node(r["target"], r["b"], 0))]


@rule("graphs/network/positioned-network")
def _(rows, context):
    at = {n["id"]: (n["x"], n["y"]) for n in context["nodes"]}
    return [fact("shape", path=[at[r["source"]], at[r["target"]]]) for r in rows] + [f for name, (x, y) in at.items() for f in node(name, x, y)]


@rule("graphs/network/directed-network")
def _(rows, context):
    return [f for r in rows for f in (fact("arrow", fromX=r["x1"], fromY=r["y1"], toX=r["x2"], toY=r["y2"]),
                                      *node(r["source"], r["x1"], r["y1"]), *node(r["target"], r["x2"], r["y2"]))]


@rule("fields/planar-path/planar-route-paths")
def _(rows, context):
    return [fact("shape", series=name, path=[(r["x"], r["y"]) for r in sorted(members, key=lambda r: r["sequence"])])
            for name, members in grouped(rows, "route").items()]


def sector(start, end, inner, outer):
    """The corners of a ring sector whose arcs are cut into pieces of at most 45 degrees."""
    pieces = max(1, math.ceil((end - start) / 45 - 1e-12))
    turns = [start + (end - start) * i / pieces for i in range(pieces + 1)]
    if end - start >= 360:
        return [around(r, t) for r, ts in ((outer, turns), (inner, turns[::-1])) if r for t in ts]
    return [around(inner, start)] + [around(outer, t) for t in turns] + ([around(inner, t) for t in turns[:0:-1]] if inner else [])


@rule("trees/hierarchy-layout/radial-hierarchy")
def _(rows, context):
    # Every child takes its part of the angle of its parent, after the children before it.
    levels, turn, used, out = max(r["depth"] for r in rows) + 1, {}, {}, []
    for i, r in enumerate(rows):
        start, share = (0, 360) if r["parent"] == context["rootSentinel"] else (used[r["parent"]], r["weight"] * 360 / rows[0]["weight"])
        turn[r["node"]] = (start, start + share)
        used[r["node"]] = start
        if r["parent"] in used:
            used[r["parent"]] += share
        # The disc in the middle has half the radius that a ring is wide.
        inner, outer = max(0, r["depth"] - 0.5) / (levels - 0.5), (r["depth"] + 0.5) / (levels - 0.5)
        x, y = around((inner + outer) / 2, start + share / 2) if r["depth"] else (0, 0)
        out += [fact("shape", id=f"row{i}", path=opened(sector(start, start + share, inner, outer))), fact("label", text=r["node"], x=x, y=y)]
    return out


@rule("keyed-measures/gauge/bounded-value-gauge")
def _(rows, context):
    r = rows[0]
    end = 270 * (r["value"] - r["lower"]) / (r["upper"] - r["lower"]) - 135
    return [fact("shape", path=sector(-135, end, 0.76, 1))] + [fact("label", text=t) for t in (f"{r['value']:g}", f"{r['lower']:g}", f"{r['upper']:g}", r["name"], context["unit"])]


@rule("keyed-measures/gauge/concentric-progress-rings")
def _(rows, context):
    out, step = [], 0.78 / max(3, len(rows))
    for i, r in enumerate(rows):
        share, outer = (r["value"] - r["lower"]) / (r["upper"] - r["lower"]), 1 - i * step
        out += [fact("shape", path=sector(0, 270 * share, outer - 0.72 * step, outer)), fact("label", text=f"{r['name']} {share * 100:g} %", y=outer - 0.36 * step)]
    return out


@rule("keyed-measures/bar/population-pyramid")
def _(rows, context):
    sides = list(grouped(rows, "side"))
    return [fact("bar", category=r["stratum"], start=0, end=r["count"] * (-1 if r["side"] == sides[0] else 1), series=r["side"]) for r in rows]


@rule("keyed-measures/bar/horizontal-ranked-bar")
def _(rows, context):
    ranked = sorted(rows, key=lambda r: -r["value"])
    return [fact("bar", category=r["category"], start=0, end=r["value"]) for r in ranked] + [("categories", [r["category"] for r in ranked])]


# MARK: The checks

# These rules check the order themselves, or the names on the axis are made from a number.
OWN_ORDER = {"keyed-measures/bar/horizontal-ranked-bar", "keyed-measures/bar/pareto-column", "indexed-series/rank-frames/ranked-bar-sequence",
             "sample-populations/estimate-interval/forest-effect-interval", "sample-populations/estimate-interval/point-interval-estimate"}

def drawn(contract, plan):
    """Problems of the marks, the units and the orders."""
    rows, context = contract["example"]["data"], contract["example"]["context"]
    marks = Marks(plan)
    problems = []
    make = RULES.get(plan["selector"])
    if make is None:
        return ["no rule says what this profile has to draw"]
    facts = make(rows, context)
    explained = set()
    for wanted in facts:
        if wanted[0] == "count":
            found = sum(map(wanted[1], marks))
            if found != wanted[2]:
                problems.append(f"{found} {wanted[3]} drawn instead of {wanted[2]}")
        elif wanted[0] == "runs":
            found = len({m["id"] for m in marks if m["kind"] == "vertex"})
            if found != wanted[1]:
                problems.append(f"{found} lines instead of {wanted[1]}")
        elif wanted[0] == "categories":
            if wanted[1] not in orders(plan):
                problems.append(f"no axis lists {wanted[1]}")
        else:
            found = marks.find(wanted[0], **wanted[1])
            explained.update(map(id, found))
            if not found:
                problems.append(f"no {wanted[0]} with {wanted[1]}")
    # A mark of the same kind that no row asked for shows data that do not exist.
    kinds = {f[0] for f in facts} & {"bar", "block", "sector", "arrow", "point", "vertex", "sample", "image"}
    if not any(f[0] == "count" and f[2] for f in facts):
        problems += [f"nothing in the input explains {m['kind']} {m['id']}" for m in marks if m["kind"] in kinds and Marks.is_data(m) and id(m) not in explained]
    allowed = declared(rows, context)
    for order in orders(plan):
        if order not in allowed and plan["selector"] not in OWN_ORDER:
            problems.append(f"an axis lists {order}, which is no declared order")
    problems += [f"unit '{unit}' is not shown" for unit in units(context) if not has_word(shown_text(plan), unit)]
    return problems


def orders(plan):
    out = []
    for panel in plan["panels"]:
        for side in ("x", "y"):
            scale = panel[side]["scale"]
            if "category" in scale:
                out.append(scale["category"]["_0"])
    return out


def units(context):
    return [value for key, value in context.items() if (key == "unit" or key.endswith("Unit")) and isinstance(value, str)]


def has_word(text, word):
    return re.search(r"(?<!\w)" + re.escape(word) + r"(?!\w)", text) is not None


def candles(rows):
    return [f for r in rows for f in (
        fact("rule", at=r["period"], **{"from": r["low"], "to": r["high"]}),
        fact("cell", x=r["period"], y=r["close"]) if r["close"] == r["open"] else
        fact("bar", category=r["period"], start=min(r["open"], r["close"]), end=max(r["open"], r["close"]), series="Close above open" if r["close"] > r["open"] else "Close below open"))]


@rule("indexed-series/financial/price-with-volume")
def _(rows, context):
    return candles(rows) + [fact("bar", category=r["period"], rightstart=0, rightend=r["volume"]) for r in rows]


@rule("indexed-series/financial/high-low-close")
def _(rows, context):
    place = context["sessionOrder"].index
    return [f for r in rows for f in (
        fact("rule", at=r["period"], **{"from": r["low"], "to": r["high"]}),
        fact("shape", path=[(place(r["period"]), r["close"]), (place(r["period"]) + 0.33, r["close"])]))]


@rule("indexed-series/bar/combined-period-series")
def _(rows, context):
    series, place, facts = {s["name"]: s for s in context["series"]}, context["periodOrder"].index, []
    for r in rows:
        own = series[r["series"]]
        right = own.get("axis") == "right"
        side, name = "right" if right else "", r["series"] + (" (right)" if right else "")
        if own["mark"] == "column":
            facts.append(fact("bar", category=r["period"], series=name, **{side + "start": 0, side + "end": r["value"]}))
        else:
            facts += [fact(kind, x=place(r["period"]), series=name, **{side + "y": r["value"]}) for kind in ("vertex", "point")]
    return facts


@rule("keyed-measures/bar/pareto-column")
def _(rows, context):
    # The rest stands last, however large it is.
    ranked = sorted(rows, key=lambda r: (r["category"] == context.get("restCategory"), -r["value"]))
    total, facts = sum(r["value"] for r in rows), [("categories", [r["category"] for r in ranked])]
    for i, r in enumerate(ranked):
        share = 100 * sum(q["value"] for q in ranked[:i + 1]) / total
        facts += [fact("bar", category=r["category"], start=0, end=r["value"], series=context["unit"])] + [
            fact(kind, x=i, righty=share, series="Cumulative share") for kind in ("vertex", "point")]
    return facts + [fact("rule", at=0.8 * total)]


@rule("multivariate-observations/scatter/grouped-area-bubble")
def _(rows, context):
    top = max(r["size"] for r in rows)
    return [fact("point", x=r["x"], y=r["y"], series=r["group"], relradius=math.sqrt(r["size"] / top)) for r in rows] + [
        fact("label", text=r["name"], x=r["x"], y=r["y"]) for r in rows if "name" in r]


def shown_text(plan):
    parts = list(plan["notes"]) + [e["label"] for e in plan["legend"]]
    if plan.get("colorScale"):
        parts.append(plan["colorScale"]["title"])
    for panel in plan["panels"]:
        parts.append(panel.get("title") or "")
        parts += [panel[side]["title"] for side in ("x", "y", "trailing") if panel.get(side) and not panel[side]["hidden"]]
    return "\n".join(parts)


def declared(rows, context):
    """Orders that the input declares: the first appearance of each name, or a list in the context."""
    out = [list(dict.fromkeys(str(row.get(field)) for row in rows)) for field in rows[0]]
    for value in context.values():
        if isinstance(value, list):
            out.append([str(v) for v in value])
        elif isinstance(value, str) and "," in value:
            out.append(value.split(","))
    return out


# MARK: What is spoken

# Items that stand for something else than one row, written down by hand from the examples.
ITEMS = {
    "keyed-measures/unit/isotype-unit": [("A", "2 \u00d7 1 item"), ("B", "3 \u00d7 1 item")],
    "keyed-measures/unit/waffle-composition": [("A", "3 of 4 cells"), ("B", "1 of 4 cells")],
    "sample-populations/box/grouped-sample-boxplot": [
        ("Batch A", "low 3, q1 5.5, median 8, q3 12, high 16"), ("Batch B", "low 6, q1 7.5, median 10, q3 11.75, high 12, outliers 19")],
    "sample-populations/dot/grouped-strip-with-summary": [
        ("Bench A, a1", "value 2"), ("Bench A, a2", "value 5"), ("Bench A, a3", "value 6"), ("Bench A, median", "5 of 3 observations"),
        ("Bench B, b1", "value 1"), ("Bench B, b2", "value 2"), ("Bench B, b3", "value 9"), ("Bench B, median", "2 of 3 observations")],
    "sample-populations/histogram/empirical-cdf": [
        ("A, 1", "fraction 0.5, 2 equal observations"), ("A, 3", "fraction 0.75"), ("A, 5", "fraction 1"),
        ("B, 2", "fraction 0.333333"), ("B, 4", "fraction 0.666667"), ("B, 6", "fraction 1")],
    "sample-populations/histogram/sample-frequency-histogram": [("0 to 10", "count 2"), ("10 to 20", "count 3"), ("20 to 30", "count 5"), ("30 to 40", "count 1")],
    "sample-populations/dot/stacked-observation-dots": [("2", "2 observations"), ("3", "1 observation"), ("4", "1 observation")],
    "indexed-series/rank-frames/ranked-bar-sequence": [("Birch", "rank 1, value 9"), ("Cedar", "rank 2, value 5"), ("Pine", "rank 3, value 4")],
    "trees/tree/cluster-dendrogram": [("A", "child of root, 2 children"), ("B", "child of root, leaf"), ("a", "child of A, leaf"),
                                      ("b", "child of A, leaf"), ("root", "root, 2 children")],
    # A weight of zero is no edge.
    "graphs/network/weighted-adjacency-matrix": [("A to A", "no edge"), ("A to B", "weight 5"), ("B to A", "weight 2"), ("B to B", "no edge")],
    "multivariate-observations/ternary/ternary-composition": [("M1", "A 50 %, B 30 %, C 20 %"), ("M2", "A 20 %, B 25 %, C 55 %"), ("M3", "A 10 %, B 70 %, C 20 %")],
}
# Fields whose content is spoken in other words, or that only place a mark on the page. The table still has every one of them.
UNSPOKEN = {
    "graphs/network/directed-network": {"x1", "x2", "y1", "y2"},
    "keyed-measures/polar-area/radial-rose-area": {"sector"},
    "multivariate-observations/parallel-coordinates/parallel-coordinate-profile": {"axis"},
    "multivariate-observations/radar/radar-profile": {"axis"},
    "trees/hierarchy-layout/weighted-packed-containment": {"parent", "x", "y", "r"},
    "trees/hierarchy-layout/icicle": {"parent", "x0", "x1"},
    # The parent is spoken as "in", for the root there is none.
    "trees/hierarchy-layout/radial-hierarchy": {"parent"},
    "trees/hierarchy-layout/treemap": {"parent", "x0", "x1", "y0", "y1"},
}


def cell(value):
    if value is None:
        return ""
    if isinstance(value, list):
        return " ".join(map(cell, value))
    if not number(value):
        return str(value)
    # Every digit of the input. The examples have no number that needs an exponent.
    text = format(Decimal(repr(value)), "f")
    return text.rstrip("0").rstrip(".") if "." in text else text


def plain(text):
    return text.replace("\u2212", "-")


def tells(item, row, silent):
    """The label and the value say every field of the row, a number only as a whole number of its own."""
    text = plain(item["label"] + " | " + item["value"])
    found = {float(n) for n in re.findall(r"(?<![\w.])-?\d+(?:\.\d+)?(?![\w.]*\d)", text)}
    for field, value in row.items():
        if field in silent:
            continue
        if number(value) and value not in found:
            return False
        if isinstance(value, str) and value not in text:
            return False
    return True


def spoken(contract, plan):
    """Problems of the summary, the items and the table that replace the drawing for a reader who cannot see it."""
    rows, context = contract["example"]["data"], contract["example"]["context"]
    selector, items, table = plan["selector"], plan["items"], plan["table"]
    problems = []
    if not plan["summary"].startswith(contract["purpose"]):
        problems.append("the summary does not start with the purpose")
    if f"{len(items)} data item" not in plan["summary"]:
        problems.append("the summary does not count the items")
    said = plan["summary"] + " " + " ".join(i["label"] + " " + i["value"] for i in items)
    problems += [f"unit '{unit}' is not spoken" for unit in units(context) if not has_word(said, unit)]

    if selector in ITEMS:
        if [(i["label"], plain(i["value"])) for i in items] != ITEMS[selector]:
            problems.append("the items differ from the expected list")
    elif len(items) != len(rows):
        problems.append(f"{len(items)} items for {len(rows)} rows")
    else:
        left = list(items)
        for index, row in enumerate(rows):
            match = next((i for i in left if tells(i, row, UNSPOKEN.get(selector, ()))), None)
            if match is None:
                problems.append(f"no item says row {index}: {row}")
            else:
                left.remove(match)
    if [i["id"] for i in items] != list(range(len(items))):
        problems.append("the items are not numbered in their order")

    if len(set(table["columns"])) != len(table["columns"]) or set(table["columns"]) != {field for row in rows for field in row}:
        problems.append("the table has other columns than the input")
    elif [[plain(c) for c in line] for line in table["rows"]] != [[cell(row.get(c)) for c in table["columns"]] for row in rows]:
        problems.append("the table differs from the input")
    return problems
