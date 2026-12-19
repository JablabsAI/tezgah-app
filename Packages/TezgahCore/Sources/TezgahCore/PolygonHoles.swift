import Foundation

// v5: countertops with holes (sink, cooktop, things standing on the counter). The outer outline
// and each hole are simple polygons; holes are joined to the outline with "bridges" (Eberly,
// "Triangulation by Ear Clipping") and the resulting weakly simple ring is ear-clipped.

/// A triangulated polygon with holes: `points` = outer ring followed by every hole ring,
/// `indices` = triangles into `points`, each counter-clockwise in (x, y).
public struct HoledTriangulation: Equatable, Sendable {
    public let points: [Point2]
    public let indices: [UInt32]
}

public extension PolygonBuilder {
    /// Smallest hole kept (m²): smaller ones are noise (mask speckles, a crumb).
    static let defaultMinHoleArea: Double = 0.002

    /// Cleans the holes and keeps the usable ones: at least 3 corners and `minArea`, every corner
    /// strictly inside `outline`, no edge crossing the outline, not overlapping a hole kept before.
    /// Invalid holes are dropped (never an error: the countertop itself is fine).
    static func validHoles(_ holes: [[Point2]], in outline: [Point2], minArea: Double = defaultMinHoleArea) -> [[Point2]] {
        var kept: [[Point2]] = []
        for raw in holes {
            let hole = clean(raw)
            guard hole.count >= 3, area(hole) >= minArea, !isSelfIntersecting(hole) else { continue }
            guard hole.allSatisfy({ MaskOps.contains(outline, $0) }) else { continue }
            guard !ringsCross(hole, outline) else { continue }
            let overlaps = kept.contains { other in
                ringsCross(hole, other)
                    || hole.contains(where: { MaskOps.contains(other, $0) })
                    || other.contains(where: { MaskOps.contains(hole, $0) })
            }
            guard !overlaps else { continue }
            kept.append(hole)
        }
        return kept
    }

    /// True when an edge of `a` intersects an edge of `b`.
    static func ringsCross(_ a: [Point2], _ b: [Point2]) -> Bool {
        for i in 0..<a.count {
            let a1 = a[i]
            let a2 = a[(i + 1) % a.count]
            for j in 0..<b.count where segmentsCross(a1, a2, b[j], b[(j + 1) % b.count]) {
                return true
            }
        }
        return false
    }

    /// Proper or touching intersection of two segments.
    static func segmentsCross(_ p1: Point2, _ p2: Point2, _ q1: Point2, _ q2: Point2) -> Bool {
        let d1 = Vec.cross(q1, q2, p1)
        let d2 = Vec.cross(q1, q2, p2)
        let d3 = Vec.cross(p1, p2, q1)
        let d4 = Vec.cross(p1, p2, q2)
        return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
    }

    /// Ear clipping of a polygon with holes. `holes` must already be valid (`validHoles`).
    /// Without holes this is `triangulate(outline)`. Empty `indices` when it fails.
    static func triangulate(outline: [Point2], holes: [[Point2]]) -> HoledTriangulation {
        var points = outline
        guard !holes.isEmpty else {
            return HoledTriangulation(points: points, indices: triangulate(outline))
        }
        // Ring of point indices: outer counter-clockwise, holes clockwise.
        var ring: [Int] = signedArea(outline) >= 0 ? Array(0..<outline.count) : Array((0..<outline.count).reversed())
        var holeRings: [[Int]] = []
        for hole in holes {
            let base = points.count
            points.append(contentsOf: hole)
            let indices = Array(base..<(base + hole.count))
            holeRings.append(signedArea(hole) <= 0 ? indices : Array(indices.reversed()))
        }
        // Rightmost hole first (its bridge can never cross a hole that is merged later).
        holeRings.sort { maxX(points, $0) > maxX(points, $1) }
        for hole in holeRings {
            guard let merged = bridge(hole: hole, into: ring, points: points) else {
                return HoledTriangulation(points: points, indices: [])
            }
            ring = merged
        }
        let ringPoints = ring.map { points[$0] }
        let local = clipRing(ringPoints)
        return HoledTriangulation(points: points, indices: local.map { UInt32(ring[Int($0)]) })
    }

    private static func maxX(_ points: [Point2], _ ring: [Int]) -> Float {
        ring.map { points[$0].x }.max() ?? -.greatestFiniteMagnitude
    }

    /// Joins `hole` (clockwise) into `ring` (counter-clockwise) through a mutually visible pair.
    private static func bridge(hole: [Int], into ring: [Int], points: [Point2]) -> [Int]? {
        // M: hole vertex with the biggest x (ties: smallest y).
        guard let mPos = hole.indices.max(by: { a, b in
            let pa = points[hole[a]]
            let pb = points[hole[b]]
            return pa.x == pb.x ? pa.y > pb.y : pa.x < pb.x
        }) else { return nil }
        let m = points[hole[mPos]]

        // Nearest ring edge hit by the ray from M towards +x.
        var bestX = Float.greatestFiniteMagnitude
        var bestEdge = -1
        let n = ring.count
        for k in 0..<n {
            let a = points[ring[k]]
            let b = points[ring[(k + 1) % n]]
            // Edge must straddle the ray's line (half-open in y to count a vertex once).
            guard (a.y <= m.y && b.y > m.y) || (b.y <= m.y && a.y > m.y) else { continue }
            let t = (m.y - a.y) / (b.y - a.y)
            let x = a.x + t * (b.x - a.x)
            guard x >= m.x, x < bestX else { continue }
            bestX = x
            bestEdge = k
        }
        guard bestEdge >= 0 else { return nil }
        let ia = bestEdge
        let ib = (bestEdge + 1) % n
        let intersection = Point2(bestX, m.y)
        // Candidate P: the edge end with the bigger x.
        var pPos = points[ring[ia]].x >= points[ring[ib]].x ? ia : ib
        let candidate = pPos
        let p = points[ring[candidate]]
        if p != intersection {
            // A reflex ring vertex inside triangle (M, I, P) blocks the view: take the one with the
            // smallest angle to the ray (then the closest).
            var bestAngle = Double.greatestFiniteMagnitude
            var bestDistance = Double.greatestFiniteMagnitude
            for k in 0..<n where k != candidate {
                let v = points[ring[k]]
                guard v.x >= m.x else { continue }
                let prev = points[ring[(k + n - 1) % n]]
                let next = points[ring[(k + 1) % n]]
                guard Vec.cross(prev, v, next) < 0 else { continue } // reflex in a CCW ring
                guard insideOrOnTriangle(v, m, intersection, p) else { continue }
                let dx = Double(v.x - m.x)
                let dy = Double(v.y - m.y)
                let angle = abs(atan2(dy, dx))
                let distance = dx * dx + dy * dy
                if angle < bestAngle - 1e-12 || (abs(angle - bestAngle) <= 1e-12 && distance < bestDistance) {
                    bestAngle = angle
                    bestDistance = distance
                    pPos = k
                }
            }
        }
        // ring[..pPos], hole from M around back to M, ring[pPos...]
        var merged: [Int] = Array(ring[...pPos])
        for step in 0...hole.count {
            merged.append(hole[(mPos + step) % hole.count])
        }
        merged.append(contentsOf: ring[pPos...])
        return merged
    }

    private static func insideOrOnTriangle(_ p: Point2, _ a: Point2, _ b: Point2, _ c: Point2) -> Bool {
        let d1 = Vec.cross(a, b, p)
        let d2 = Vec.cross(b, c, p)
        let d3 = Vec.cross(c, a, p)
        let hasNegative = d1 < 0 || d2 < 0 || d3 < 0
        let hasPositive = d1 > 0 || d2 > 0 || d3 > 0
        return !(hasNegative && hasPositive)
    }

    /// Ear clipping of a counter-clockwise, weakly simple ring (bridge vertices appear twice).
    /// Only points strictly inside a candidate ear block it (the bridge's copies lie on its edges).
    static func clipRing(_ pts: [Point2]) -> [UInt32] {
        let n = pts.count
        guard n >= 3 else { return [] }
        var idx = Array(0..<n)
        var out: [UInt32] = []
        out.reserveCapacity((n - 2) * 3)
        var guardCount = 0
        while idx.count > 3 && guardCount < n * n {
            guardCount += 1
            var clipped = false
            for k in 0..<idx.count {
                let ip = idx[(k + idx.count - 1) % idx.count]
                let ic = idx[k]
                let inx = idx[(k + 1) % idx.count]
                let a = pts[ip]
                let b = pts[ic]
                let c = pts[inx]
                guard Vec.cross(a, b, c) > 1e-12 else { continue }
                var blocked = false
                for j in idx where j != ip && j != ic && j != inx {
                    let p = pts[j]
                    if p == a || p == b || p == c { continue }
                    if Vec.cross(a, b, p) > 1e-12 && Vec.cross(b, c, p) > 1e-12 && Vec.cross(c, a, p) > 1e-12 {
                        blocked = true
                        break
                    }
                }
                guard !blocked else { continue }
                out.append(contentsOf: [UInt32(ip), UInt32(ic), UInt32(inx)])
                idx.remove(at: k)
                clipped = true
                break
            }
            if !clipped {
                // Degenerate corner (collinear / zero-length bridge step): drop it, else give up the rest.
                if let k = idx.indices.first(where: { k in
                    let pa = pts[idx[(k + idx.count - 1) % idx.count]]
                    let pb = pts[idx[k]]
                    let pc = pts[idx[(k + 1) % idx.count]]
                    return abs(Vec.cross(pa, pb, pc)) <= 1e-12
                }) {
                    idx.remove(at: k)
                    continue
                }
                break
            }
        }
        if idx.count == 3, Vec.cross(pts[idx[0]], pts[idx[1]], pts[idx[2]]) > 1e-12 {
            out.append(contentsOf: [UInt32(idx[0]), UInt32(idx[1]), UInt32(idx[2])])
        }
        return out
    }
}
