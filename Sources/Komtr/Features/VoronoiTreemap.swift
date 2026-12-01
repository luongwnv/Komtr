import Foundation
import CoreGraphics
import SwiftUI

typealias Polygon = [CGPoint]

enum Geometry {
    static func area(_ p: Polygon) -> CGFloat {
        guard p.count > 2 else { return 0 }
        var a: CGFloat = 0
        for i in 0..<p.count {
            let j = (i + 1) % p.count
            a += p[i].x * p[j].y - p[j].x * p[i].y
        }
        return abs(a) / 2
    }

    static func centroid(_ p: Polygon) -> CGPoint? {
        guard p.count > 2 else { return nil }
        var cx: CGFloat = 0, cy: CGFloat = 0, a: CGFloat = 0
        for i in 0..<p.count {
            let j = (i + 1) % p.count
            let cross = p[i].x * p[j].y - p[j].x * p[i].y
            a += cross
            cx += (p[i].x + p[j].x) * cross
            cy += (p[i].y + p[j].y) * cross
        }
        guard abs(a) > 1e-9 else { return nil }
        return CGPoint(x: cx / (3 * a), y: cy / (3 * a))
    }

    static func clip(_ poly: Polygon, a: CGPoint, b: CGFloat) -> Polygon {
        guard !poly.isEmpty else { return poly }
        var out: Polygon = []
        out.reserveCapacity(poly.count + 1)
        func val(_ p: CGPoint) -> CGFloat { a.x * p.x + a.y * p.y - b }
        for i in 0..<poly.count {
            let cur = poly[i], nxt = poly[(i + 1) % poly.count]
            let vc = val(cur), vn = val(nxt)
            if vc <= 0 { out.append(cur) }
            if (vc <= 0) != (vn <= 0) {
                let t = vc / (vc - vn)
                out.append(CGPoint(x: cur.x + (nxt.x - cur.x) * t, y: cur.y + (nxt.y - cur.y) * t))
            }
        }
        return out
    }

    static func simplify(_ poly: Polygon) -> Polygon {
        var pts: Polygon = []
        for p in poly where pts.last.map({ hypot($0.x - p.x, $0.y - p.y) > 1.5 }) ?? true { pts.append(p) }
        if pts.count > 2, let f = pts.first, let l = pts.last, hypot(f.x - l.x, f.y - l.y) <= 1.5 { pts.removeLast() }
        var changed = true
        while changed && pts.count > 3 {
            changed = false
            for i in 0..<pts.count {
                let a = pts[(i + pts.count - 1) % pts.count], b = pts[i], c = pts[(i + 1) % pts.count]
                let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
                if abs(cross) < 0.5 * max(1, hypot(c.x - a.x, c.y - a.y)) {
                    pts.remove(at: i)
                    changed = true
                    break
                }
            }
        }
        return pts
    }

    static func shrink(_ poly: Polygon, by d: CGFloat) -> Polygon? {
        guard let c = centroid(poly) else { return nil }
        let b = bounds(poly)
        let k = max(0, 1 - 2 * d / max(1, min(b.width, b.height)))
        guard k > 0.05 else { return nil }
        return poly.map { CGPoint(x: c.x + ($0.x - c.x) * k, y: c.y + ($0.y - c.y) * k) }
    }

    static func inset(_ raw: Polygon, by d: CGFloat) -> Polygon? {
        let poly = simplify(raw)
        let n = poly.count
        guard n > 2, area(poly) > d * d * 6 else { return nil }
        if let r = offsetInset(poly, by: d), r.allSatisfy({ contains(poly, $0) }) { return r }
        return shrink(poly, by: d)
    }

    private static func offsetInset(_ poly: Polygon, by d: CGFloat) -> Polygon? {
        let n = poly.count
        let ccw = signedArea(poly) > 0
        var lines: [(CGPoint, CGPoint)] = []
        for i in 0..<n {
            let p1 = poly[i], p2 = poly[(i + 1) % n]
            let dx = p2.x - p1.x, dy = p2.y - p1.y
            let len = max(hypot(dx, dy), 1e-6)
            var nx = -dy / len, ny = dx / len
            if !ccw { nx = -nx; ny = -ny }
            lines.append((CGPoint(x: p1.x + nx * d, y: p1.y + ny * d), CGPoint(x: p2.x + nx * d, y: p2.y + ny * d)))
        }
        var result: Polygon = []
        for i in 0..<n {
            let l1 = lines[(i + n - 1) % n], l2 = lines[i]
            guard let x = intersect(l1.0, l1.1, l2.0, l2.1) else { continue }
            result.append(x)
        }
        guard result.count > 2, signedArea(result) * signedArea(poly) > 0, area(result) > 4 else { return nil }
        return result
    }

    static func signedArea(_ p: Polygon) -> CGFloat {
        var a: CGFloat = 0
        for i in 0..<p.count {
            let j = (i + 1) % p.count
            a += p[i].x * p[j].y - p[j].x * p[i].y
        }
        return a / 2
    }

    static func intersect(_ a1: CGPoint, _ a2: CGPoint, _ b1: CGPoint, _ b2: CGPoint) -> CGPoint? {
        let d = (a1.x - a2.x) * (b1.y - b2.y) - (a1.y - a2.y) * (b1.x - b2.x)
        guard abs(d) > 1e-9 else { return nil }
        let t = ((a1.x - b1.x) * (b1.y - b2.y) - (a1.y - b1.y) * (b1.x - b2.x)) / d
        return CGPoint(x: a1.x + t * (a2.x - a1.x), y: a1.y + t * (a2.y - a1.y))
    }

    static func blunt(_ poly: Polygon) -> Polygon {
        let n = poly.count
        guard n > 2 else { return poly }
        var out: Polygon = []
        for i in 0..<n {
            let prev = poly[(i + n - 1) % n], cur = poly[i], next = poly[(i + 1) % n]
            let v1 = CGPoint(x: prev.x - cur.x, y: prev.y - cur.y), v2 = CGPoint(x: next.x - cur.x, y: next.y - cur.y)
            let l1 = hypot(v1.x, v1.y), l2 = hypot(v2.x, v2.y)
            guard l1 > 0.5, l2 > 0.5 else { out.append(cur); continue }
            let cosA = (v1.x * v2.x + v1.y * v2.y) / (l1 * l2)
            if cosA > 0.35 {
                let cut = min(l1, l2) * 0.38
                out.append(CGPoint(x: cur.x + v1.x / l1 * cut, y: cur.y + v1.y / l1 * cut))
                out.append(CGPoint(x: cur.x + v2.x / l2 * cut, y: cur.y + v2.y / l2 * cut))
            } else {
                out.append(cur)
            }
        }
        return out
    }

    static func roundedPath(_ raw: Polygon, radius: CGFloat) -> Path {
        let poly = blunt(raw)
        var path = Path()
        let n = poly.count
        guard n > 2 else { return path }
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        path.move(to: mid(poly[n - 1], poly[0]))
        for i in 0..<n {
            let cur = poly[i], next = poly[(i + 1) % n], prev = poly[(i + n - 1) % n]
            let r = min(radius, hypot(cur.x - prev.x, cur.y - prev.y) * 0.45, hypot(next.x - cur.x, next.y - cur.y) * 0.45)
            path.addArc(tangent1End: cur, tangent2End: mid(cur, next), radius: max(0, r))
        }
        path.closeSubpath()
        return path
    }

    static func contains(_ poly: Polygon, _ p: CGPoint) -> Bool {
        var inside = false
        var j = poly.count - 1
        for i in 0..<poly.count {
            let a = poly[i], b = poly[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }

    static func bounds(_ poly: Polygon) -> CGRect {
        guard let f = poly.first else { return .zero }
        var r = CGRect(origin: f, size: .zero)
        for p in poly { r = r.union(CGRect(origin: p, size: .zero)) }
        return r
    }
}

enum VoronoiTreemap {
    static func layout(weights: [Double], in region: Polygon, iterations: Int = 160, seed: Int = 7) -> [Polygon] {
        let n = weights.count
        guard n > 0 else { return [] }
        if n == 1 { return [region] }
        let total = max(weights.reduce(0, +), 1e-9)
        let regionArea = Geometry.area(region)
        let targets = weights.map { CGFloat($0 / total) * regionArea }
        let b = Geometry.bounds(region)
        let center = Geometry.centroid(region) ?? CGPoint(x: b.midX, y: b.midY)

        var sites: [CGPoint] = []
        let golden = CGFloat.pi * (3 - sqrt(5))
        var rng = UInt64(seed &* 2654435761 &+ n)
        func rand() -> CGFloat {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((rng >> 33) % 10000) / 10000
        }
        let order = weights.indices.sorted { weights[$0] > weights[$1] }
        var placed = [CGPoint](repeating: center, count: n)
        for (rank, idx) in order.enumerated() {
            let r = sqrt(CGFloat(rank) + 0.5) / sqrt(CGFloat(n)) * 0.42
            let a = CGFloat(rank) * golden + rand() * 0.3
            var p = CGPoint(x: center.x + cos(a) * r * b.width, y: center.y + sin(a) * r * b.height)
            var tries = 0
            while !Geometry.contains(region, p) && tries < 12 {
                p = CGPoint(x: (p.x + center.x) / 2, y: (p.y + center.y) / 2)
                tries += 1
            }
            placed[idx] = p
        }
        sites = placed
        var w = [CGFloat](repeating: regionArea / CGFloat(n) * 0.02, count: n)
        var cells = [Polygon](repeating: [], count: n)

        for iter in 0..<iterations {
            cells = power(sites: sites, weights: w, region: region)
            var maxErr: CGFloat = 0
            for i in 0..<n {
                if let c = Geometry.centroid(cells[i]), Geometry.contains(region, c) { sites[i] = c }
            }
            for i in 0..<n {
                let a = max(Geometry.area(cells[i]), 1)
                let f = targets[i] / a
                maxErr = max(maxErr, abs(1 - f))
                w[i] = max(1, w[i] * pow(f, 0.9))
            }
            for i in 0..<n {
                var nearest = CGFloat.greatestFiniteMagnitude
                for j in 0..<n where j != i {
                    nearest = min(nearest, hypot(sites[i].x - sites[j].x, sites[i].y - sites[j].y))
                }
                let cap = nearest * nearest * 0.95
                if w[i] > cap { w[i] = cap }
            }
            if iter > 30 && maxErr < 0.015 { break }
        }
        return power(sites: sites, weights: w, region: region)
    }

    static func power(sites: [CGPoint], weights: [CGFloat], region: Polygon) -> [Polygon] {
        let n = sites.count
        var result = [Polygon](repeating: [], count: n)
        for i in 0..<n {
            var poly = region
            let pi = sites[i]
            for j in 0..<n where j != i {
                let pj = sites[j]
                let a = CGPoint(x: 2 * (pj.x - pi.x), y: 2 * (pj.y - pi.y))
                let b = (pj.x * pj.x + pj.y * pj.y) - (pi.x * pi.x + pi.y * pi.y) - weights[j] + weights[i]
                poly = Geometry.clip(poly, a: a, b: b)
                if poly.count < 3 { break }
            }
            result[i] = poly
        }
        return result
    }
}
