// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore

/// Structural checks on a finished plan: everything finite, on its axes and inside the panel.
enum PlanAudit {
    static func problems(_ plan: ChartPlan) -> [String] {
        var out: [String] = []
        for (index, panel) in plan.panels.enumerated() {
            func check(_ value: PlanValue, _ axis: Axis, _ what: String, slack: Double = 1e-9) {
                switch (value, axis.scale) {
                case (.category(let name), .category(let domain)):
                    if !domain.contains(name) { out.append("panel \(index): \(what) uses unknown category \(name)") }
                case (.number(let v), .number(let lower, let upper)):
                    let room = (upper - lower) * slack
                    if !v.isFinite || v < lower - room || v > upper + room { out.append("panel \(index): \(what) \(v) outside \(lower)...\(upper)") }
                case (.number(let v), .category(let domain)):
                    // Between categories: 0 is the middle of the first one.
                    if !v.isFinite || v < -0.5 || v > Double(domain.count) - 0.5 { out.append("panel \(index): \(what) \(v) outside \(domain.count) categories") }
                default: out.append("panel \(index): \(what) does not match the axis type")
                }
            }
            func x(_ v: Double, _ what: String) { check(.number(v), panel.x, what + " x") }
            func y(_ v: Double, _ what: String) { check(.number(v), panel.y, what + " y") }
            for axis in [panel.x, panel.y] {
                if case .number(let lower, let upper) = axis.scale, !(lower < upper) { out.append("empty domain \(lower)...\(upper)") }
                for tick in axis.ticks { check(.number(tick.value), Axis("", axis.scale), "tick") }
            }
            if let axis = panel.trailing {
                if axis.scale != panel.y.scale { out.append("panel \(index): the second scale is not in units of the first") }
                for tick in axis.ticks { check(.number(tick.value), panel.y, "tick at the right") }
            }
            for layer in panel.layers {
                switch layer {
                case .bars(let bars, let horizontal):
                    for bar in bars {
                        check(.category(bar.category), horizontal ? panel.y : panel.x, bar.id)
                        check(.number(bar.start), horizontal ? panel.x : panel.y, bar.id)
                        check(.number(bar.end), horizontal ? panel.x : panel.y, bar.id)
                    }
                case .cells(let cells): for c in cells { check(c.x, panel.x, c.id); check(c.y, panel.y, c.id) }
                case .blocks(let blocks):
                    for b in blocks {
                        x(b.x1, b.id); x(b.x2, b.id); y(b.y1, b.id); y(b.y2, b.id)
                        if b.x1 > b.x2 || b.y1 > b.y2 { out.append("\(b.id) is inverted") }
                    }
                case .lines(let lines):
                    for l in lines {
                        if l.points.count < 2 { out.append("line \(l.id) has \(l.points.count) points") }
                        for p in l.points { x(p.x, l.id); y(p.y, l.id) }
                    }
                case .areas(let areas): for a in areas { for s in a.samples { x(s.x, a.id); y(s.low, a.id); y(s.high, a.id) } }
                case .points(let points): for p in points { check(p.x, panel.x, p.id); check(p.y, panel.y, p.id) }
                case .rules(let rules):
                    for r in rules {
                        let (across, along) = r.direction == .horizontal ? (panel.y, panel.x) : (panel.x, panel.y)
                        check(r.at, across, "rule")
                        if let v = r.from { check(.number(v), along, "rule start") }
                        if let v = r.to { check(.number(v), along, "rule end") }
                    }
                case .sectors(let sectors):
                    for s in sectors where !(0 <= s.start && s.start < s.end && s.end <= 1 + 1e-9 && s.inner < s.outer && s.outer <= 1) { out.append("sector \(s.id) is malformed") }
                case .labels(let labels): for l in labels { check(l.x, panel.x, "label \(l.text)"); check(l.y, panel.y, "label \(l.text)") }
                case .shapes(let shapes):
                    for s in shapes {
                        for step in s.steps {
                            switch step {
                            case .move(let p), .line(let p), .curve(let p, _, _): x(p.x, s.id); y(p.y, s.id)
                            case .close: break
                            }
                        }
                    }
                case .arrows(let arrows): for a in arrows { check(a.fromX, panel.x, a.id); check(a.toX, panel.x, a.id); check(a.fromY, panel.y, a.id); check(a.toY, panel.y, a.id) }
                case .images(let images): for i in images { x(i.x, i.id); y(i.y, i.id) }
                }
            }
        }
        for item in plan.items where !plan.panels.indices.contains(item.panel) { out.append("item \(item.label) has no panel") }
        for role in plan.colorRoles {
            if case .sequential(let t) = role, !(0...1).contains(t) { out.append("scale position \(t)") }
            if case .diverging(let t) = role, !(-1...1).contains(t) { out.append("scale position \(t)") }
        }
        return out
    }
}
