// SPDX-License-Identifier: Apache-2.0
import Foundation

enum Geometry {
    /// Compass bearing in degrees, clockwise from the top.
    static func polar(_ bearing: Double, _ radius: Double) -> PlanPoint {
        let a = bearing * .pi / 180
        return PlanPoint(radius * sin(a), radius * cos(a))
    }

    static func polyline(_ points: [PlanPoint], closed: Bool = false) -> [PathStep] {
        guard let first = points.first else { return [] }
        return [.move(first)] + points.dropFirst().map(PathStep.line) + (closed ? [.close] : [])
    }

    /// Arc around `center`, clockwise, as Bézier pieces of at most 45 degrees.
    static func arc(_ center: PlanPoint, radius: Double, from: Double, to: Double) -> [PathStep] {
        let pieces = max(1, Int((abs(to - from) / 45).rounded(.up)))
        let delta = (to - from) / Double(pieces)
        let k = 4.0 / 3 * tan(delta * .pi / 180 / 4) * radius
        return (0..<pieces).map { i in
            let a = from + Double(i) * delta, b = a + delta
            let p = polar(a, radius), q = polar(b, radius)
            // Direction of clockwise travel at a bearing is that bearing plus 90 degrees.
            let s = polar(a + 90, k), e = polar(b + 90, k)
            return .curve(PlanPoint(center.x + q.x, center.y + q.y),
                          control1: PlanPoint(center.x + p.x + s.x, center.y + p.y + s.y),
                          control2: PlanPoint(center.x + q.x - e.x, center.y + q.y - e.y))
        }
    }

    static func circle(_ center: PlanPoint, _ radius: Double) -> [PathStep] {
        [.move(PlanPoint(center.x, center.y + radius))] + arc(center, radius: radius, from: 0, to: 360) + [.close]
    }

    static func wedge(from: Double, to: Double, inner: Double = 0, outer: Double) -> [PathStep] {
        let origin = PlanPoint(0, 0)
        if to - from >= 360 - 1e-9 {
            // The inner circle runs the other way round, so it stays a hole.
            return circle(origin, outer) + (inner == 0 ? [] : [.move(polar(0, inner))] + arc(origin, radius: inner, from: 360, to: 0) + [.close])
        }
        let start: [PathStep] = inner == 0 ? [.move(origin), .line(polar(from, outer))] : [.move(polar(from, inner)), .line(polar(from, outer))]
        let back: [PathStep] = inner == 0 ? [] : [.line(polar(to, inner))] + arc(origin, radius: inner, from: to, to: from)
        return start + arc(origin, radius: outer, from: from, to: to) + back + [.close]
    }

    /// The widest upright box of a height that fits into a ring sector around a centre, as far as whole thousandths. Zero if none fits.
    static func room(from: Double, to: Double, inner: Double, outer: Double, at center: PlanPoint, height: Double) -> Double {
        func fits(_ width: Double) -> Bool {
            let (w, h) = (width / 2, height / 2)
            let corners = [PlanPoint(center.x - w, center.y - h), PlanPoint(center.x + w, center.y - h), PlanPoint(center.x - w, center.y + h), PlanPoint(center.x + w, center.y + h)]
            let nearest = hypot(max(0, abs(center.x) - w), max(0, abs(center.y) - h))
            guard nearest >= inner || inner == 0, corners.allSatisfy({ hypot($0.x, $0.y) <= outer }) else { return false }
            let middle = (from + to) / 2, half = (to - from) / 2
            return half >= 180 || corners.allSatisfy { corner in
                let turn = atan2(corner.x, corner.y) * 180 / .pi - middle
                return abs(turn - (turn / 360).rounded() * 360) <= half
            }
        }
        var low = 0.0, high = 2 * outer
        guard fits(0.001) else { return 0 }
        while high - low > 0.001 { let middle = (low + high) / 2; if fits(middle) { low = middle } else { high = middle } }
        return low
    }

    /// Andrew's monotone chain, counter-clockwise, without collinear vertices.
    static func hull(_ points: [PlanPoint]) -> [PlanPoint] {
        let sorted = Array(Set(points)).sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        guard sorted.count > 2 else { return sorted }
        func cross(_ o: PlanPoint, _ a: PlanPoint, _ b: PlanPoint) -> Double {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        func chain(_ points: [PlanPoint]) -> [PlanPoint] {
            var out: [PlanPoint] = []
            for p in points {
                while out.count > 1, cross(out[out.count - 2], out[out.count - 1], p) <= 0 { out.removeLast() }
                out.append(p)
            }
            return Array(out.dropLast())
        }
        return chain(sorted) + chain(sorted.reversed())
    }
}
