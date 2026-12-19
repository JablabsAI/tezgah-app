import Foundation

/// Why a drawn outline cannot become a countertop.
public enum PolygonError: Error, Equatable {
    /// Fewer than 3 distinct corners.
    case tooFewPoints
    /// The corners do not enclose an area (all on one line / tiny).
    case degenerate
    /// Two non-adjacent edges cross each other.
    case selfIntersecting
    /// Ear clipping could not produce triangles (should not happen for valid input).
    case triangulationFailed
}

/// Orientation of a polygon in the (x, y) math plane (= world x, z).
public enum Winding: Equatable {
    case counterClockwise
    case clockwise
    case degenerate
}

/// Tunables for the countertop mesh (all lengths in meters).
public struct CounterGeometryOptions: Equatable {
    /// Real-world size of one texture tile (product `texture_size_cm` / 100).
    public var textureSizeMeters: Float
    /// Height of the top face above the drawing plane (avoids z-fighting with the real counter).
    public var topOffset: Float
    /// Height of the vertical front edge band (going down from the top face). 0 = no band.
    public var bandHeight: Float
    /// An edge is a "front" edge when cos(angle between its outward normal and the direction to
    /// the viewer) is at least this value.
    public var frontEdgeMinCos: Float

    public init(
        textureSizeMeters: Float = 0.6,
        topOffset: Float = 0.002,
        bandHeight: Float = 0.02,
        frontEdgeMinCos: Float = 0.35
    ) {
        self.textureSizeMeters = textureSizeMeters
        self.topOffset = topOffset
        self.bandHeight = bandHeight
        self.frontEdgeMinCos = frontEdgeMinCos
    }
}

/// Renderer-agnostic triangle mesh (maps 1:1 to RealityKit `MeshDescriptor`).
public struct MeshData: Equatable {
    public var positions: [Point3]
    public var normals: [Point3]
    /// Texture coordinates in tile units (1.0 = one texture tile); use a repeating sampler.
    public var uvs: [Point2]
    /// Triangle list; front faces wind counter-clockwise around their normal (right-hand rule).
    public var indices: [UInt32]

    public init(positions: [Point3] = [], normals: [Point3] = [], uvs: [Point2] = [], indices: [UInt32] = []) {
        self.positions = positions
        self.normals = normals
        self.uvs = uvs
        self.indices = indices
    }

    public var isEmpty: Bool { indices.isEmpty }
    public var vertexCount: Int { positions.count }
    public var triangleCount: Int { indices.count / 3 }

    /// Appends another mesh, offsetting its indices.
    public mutating func append(_ other: MeshData) {
        let base = UInt32(positions.count)
        positions.append(contentsOf: other.positions)
        normals.append(contentsOf: other.normals)
        uvs.append(contentsOf: other.uvs)
        indices.append(contentsOf: other.indices.map { $0 + base })
    }

    /// Adds triangle (a, b, c), flipping it if needed so that its right-hand face normal points
    /// along `expectedNormal`.
    mutating func appendTriangle(_ a: UInt32, _ b: UInt32, _ c: UInt32, facing expectedNormal: Point3) {
        let pa = positions[Int(a)]
        let pb = positions[Int(b)]
        let pc = positions[Int(c)]
        let n = Vec.cross(pb - pa, pc - pa)
        if Vec.dot(n, expectedNormal) >= 0 {
            indices.append(contentsOf: [a, b, c])
        } else {
            indices.append(contentsOf: [a, c, b])
        }
    }
}

/// How the stone texture lies on the countertop plane (anchor-local 2D space, meters).
///
/// The texture's u axis runs along the outline's longest edge, so tile seams are parallel to the
/// stone's edges (a world-axis-aligned grid shows seams as diagonal "steps" across the stone, device
/// test 2026-12-19). `origin` is the corner of the outline's bounding box in that rotated frame, so
/// every outline point has u, v >= 0 and a counter shallower than one tile has no seam across its depth.
public struct TextureFrame: Equatable, Sendable {
    /// Bounding-box corner (u = v = 0), local 2D coordinates.
    public let origin: Point2
    /// Unit vector along the longest edge.
    public let axisU: Point2
    /// `axisU` turned 90 degrees counter-clockwise in (x, y).
    public let axisV: Point2

    public init(origin: Point2, axisU: Point2) {
        self.origin = origin
        let length = max(Vec.length(axisU), 1e-9)
        let u = axisU / length
        self.axisU = u
        self.axisV = Point2(-u.y, u.x)
    }

    /// World-axis frame (u = x, v = y) at `origin`.
    public static let identity = TextureFrame(origin: Point2(0, 0), axisU: Point2(1, 0))

    /// Coordinates of a local point in this frame, meters.
    public func coordinates(of p: Point2) -> Point2 {
        let d = p - origin
        return Point2(d.x * axisU.x + d.y * axisU.y, d.x * axisV.x + d.y * axisV.y)
    }

    /// Local point of frame coordinates (u, v) in meters.
    public func point(u: Float, v: Float) -> Point2 {
        origin + axisU * u + axisV * v
    }

    /// Texture coordinates (tile units) of a local point.
    public func uv(of p: Point2, tileMeters: Float) -> Point2 {
        coordinates(of: p) / max(tileMeters, 0.01)
    }

    /// Frame for an outline: u along the longest edge (first one on ties), origin at the bounding-box
    /// minimum. Identity for fewer than 2 points.
    public static func aligned(to outline: [Point2]) -> TextureFrame {
        let n = outline.count
        guard n >= 2 else { return .identity }
        var best = 0
        var bestLength: Float = -1
        for i in 0..<n {
            let length = Vec.distance(outline[i], outline[(i + 1) % n])
            if length > bestLength {
                bestLength = length
                best = i
            }
        }
        guard bestLength > 1e-6 else { return .identity }
        let direction = outline[(best + 1) % n] - outline[best]
        let unaligned = TextureFrame(origin: Point2(0, 0), axisU: direction)
        var minU = Float.greatestFiniteMagnitude
        var minV = Float.greatestFiniteMagnitude
        for p in outline {
            let c = unaligned.coordinates(of: p)
            minU = min(minU, c.x)
            minV = min(minV, c.y)
        }
        return TextureFrame(origin: unaligned.point(u: minU, v: minV), axisU: direction)
    }

    /// Size (u, v extent, meters) of the outline's bounding box in this frame.
    public func extent(of outline: [Point2]) -> Point2 {
        var maxU: Float = 0
        var maxV: Float = 0
        for p in outline {
            let c = coordinates(of: p)
            maxU = max(maxU, c.x)
            maxV = max(maxV, c.y)
        }
        return Point2(maxU, maxV)
    }
}

/// Countertop geometry in anchor-local space (origin = first drawn corner, y up).
public struct CounterGeometry: Equatable {
    /// Cleaned outline, original drawing order (x = local X, y = local Z).
    public let outline: [Point2]
    /// Texture placement shared by the live mesh and the realistic photo.
    public let textureFrame: TextureFrame
    /// `frontEdges[i]` is true when edge outline[i] -> outline[i+1] got a front band.
    public let frontEdges: [Bool]
    /// Holes kept by `PolygonBuilder.validHoles` (sink, cooktop, things on the counter), cleaned.
    public let holes: [[Point2]]
    /// Top face (normal +y) at y = topOffset, with the holes cut out.
    public let top: MeshData
    /// Vertical front edge band(s); empty when no viewer / bandHeight 0.
    public let band: MeshData

    /// Top + band in one mesh (one material).
    public var combined: MeshData {
        var mesh = top
        mesh.append(band)
        return mesh
    }
}

/// Pure 2D polygon helpers + countertop mesh builder. No ARKit / RealityKit dependency.
public enum PolygonBuilder {
    /// Consecutive corners closer than this are merged (meters).
    public static let defaultMinPointDistance: Float = 0.005
    /// A corner closer than this to the line through its neighbours is dropped (meters).
    public static let defaultCollinearTolerance: Float = 0.003
    /// Smallest accepted countertop area (m²).
    public static let minimumArea: Double = 0.0001

    private static let eps = 1e-12

    // MARK: Projection / orientation

    /// Projects world points onto the horizontal plane through `origin` (drops y) and makes them
    /// relative to `origin`: result.x = world x - origin.x, result.y = world z - origin.z.
    public static func projectToHorizontalPlane(_ points: [Point3], origin: Point3) -> [Point2] {
        points.map { Point2($0.x - origin.x, $0.z - origin.z) }
    }

    /// Height of the countertop plane from the tapped corners' heights: the median, so one corner
    /// from a different source (plane / estimate / fallback height) cannot tilt or lift the stone.
    /// Every corner is then projected onto this one horizontal plane (the mesh is exactly planar).
    public static func planeHeight(_ heights: [Float]) -> Float? {
        guard !heights.isEmpty else { return nil }
        let sorted = heights.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 1 { return sorted[mid] }
        return (sorted[mid - 1] + sorted[mid]) / 2
    }

    /// Shoelace signed area (m²). Positive = counter-clockwise in (x, y).
    public static func signedArea(_ points: [Point2]) -> Double {
        guard points.count >= 3 else { return 0 }
        var sum = 0.0
        for i in 0..<points.count {
            let p = points[i]
            let q = points[(i + 1) % points.count]
            sum += Double(p.x) * Double(q.y) - Double(q.x) * Double(p.y)
        }
        return sum / 2
    }

    /// Absolute polygon area (m²).
    public static func area(_ points: [Point2]) -> Double {
        abs(signedArea(points))
    }

    public static func winding(_ points: [Point2]) -> Winding {
        let a = signedArea(points)
        if abs(a) < minimumArea { return .degenerate }
        return a > 0 ? .counterClockwise : .clockwise
    }

    // MARK: Cleaning

    /// Removes consecutive near-duplicates (including last vs. first).
    public static func removeDuplicates(_ points: [Point2], minDistance: Float = defaultMinPointDistance) -> [Point2] {
        var out: [Point2] = []
        out.reserveCapacity(points.count)
        for p in points {
            if let last = out.last, Vec.distance(last, p) < minDistance { continue }
            out.append(p)
        }
        while out.count > 1, let first = out.first, let last = out.last, Vec.distance(first, last) < minDistance {
            out.removeLast()
        }
        return out
    }

    /// Removes corners that lie (within `tolerance`) on the line through their two neighbours,
    /// including spikes that go out and come straight back. Never goes below 3 points.
    public static func removeCollinear(_ points: [Point2], tolerance: Float = defaultCollinearTolerance) -> [Point2] {
        var pts = points
        var changed = true
        while changed && pts.count > 3 {
            changed = false
            for i in 0..<pts.count {
                let a = pts[(i + pts.count - 1) % pts.count]
                let b = pts[i]
                let c = pts[(i + 1) % pts.count]
                if isCollinear(a, b, c, tolerance: tolerance) {
                    pts.remove(at: i)
                    changed = true
                    break
                }
            }
        }
        return pts
    }

    /// Duplicates + collinear corners, repeated until stable.
    public static func clean(
        _ points: [Point2],
        minDistance: Float = defaultMinPointDistance,
        collinearTolerance: Float = defaultCollinearTolerance
    ) -> [Point2] {
        func step(_ pts: [Point2]) -> [Point2] {
            removeCollinear(removeDuplicates(pts, minDistance: minDistance), tolerance: collinearTolerance)
        }
        var current = points
        var next = step(current)
        while next != current {
            current = next
            next = step(current)
        }
        return next
    }

    static func isCollinear(_ a: Point2, _ b: Point2, _ c: Point2, tolerance: Float) -> Bool {
        let ac = Double(Vec.distance(a, c))
        if ac < 1e-9 { return true } // b is a spike that returns to the same place
        let distanceFromLine = abs(Vec.cross(a, c, b)) / ac
        return distanceFromLine < Double(tolerance)
    }

    // MARK: Validation

    /// True if any two non-adjacent edges of the closed polygon intersect or touch.
    public static func isSelfIntersecting(_ points: [Point2]) -> Bool {
        let n = points.count
        guard n >= 4 else { return false }
        for i in 0..<n {
            let a1 = points[i]
            let a2 = points[(i + 1) % n]
            for j in (i + 1)..<n {
                // Adjacent edges share a corner: skip.
                if (i + 1) % n == j || (j + 1) % n == i { continue }
                let b1 = points[j]
                let b2 = points[(j + 1) % n]
                if segmentsIntersect(a1, a2, b1, b2) { return true }
            }
        }
        return false
    }

    /// Cleans the outline and checks that it can become a countertop.
    /// Returns the cleaned outline in the original drawing order.
    public static func validated(_ points: [Point2]) throws -> [Point2] {
        let cleaned = clean(points)
        guard cleaned.count >= 3 else { throw PolygonError.tooFewPoints }
        // Crossing lines first (QA-8): a bow-tie's two lobes cancel out in the signed area, so the
        // area test alone would say "no area" instead of "lines cross". Corners on one line (all fan
        // triangles empty) stay degenerate: their overlapping edges also count as "crossing".
        if area(cleaned) < minimumArea {
            if fanArea(cleaned) >= minimumArea, isSelfIntersecting(cleaned) {
                throw PolygonError.selfIntersecting
            }
            throw PolygonError.degenerate
        }
        guard !isSelfIntersecting(cleaned) else { throw PolygonError.selfIntersecting }
        return cleaned
    }

    /// Sum of the unsigned areas of the fan triangles (p0, pi, pi+1): 0 only when all corners lie on
    /// one line; unlike `area` it does not cancel for self-intersecting outlines.
    static func fanArea(_ points: [Point2]) -> Double {
        guard points.count >= 3 else { return 0 }
        var sum = 0.0
        for i in 1..<(points.count - 1) {
            sum += abs(Vec.cross(points[0], points[i], points[i + 1]))
        }
        return sum / 2
    }

    private static func segmentsIntersect(_ p1: Point2, _ p2: Point2, _ q1: Point2, _ q2: Point2) -> Bool {
        let d1 = Vec.cross(q1, q2, p1)
        let d2 = Vec.cross(q1, q2, p2)
        let d3 = Vec.cross(p1, p2, q1)
        let d4 = Vec.cross(p1, p2, q2)
        if ((d1 > eps && d2 < -eps) || (d1 < -eps && d2 > eps))
            && ((d3 > eps && d4 < -eps) || (d3 < -eps && d4 > eps)) {
            return true
        }
        return (abs(d1) <= eps && onSegment(q1, q2, p1))
            || (abs(d2) <= eps && onSegment(q1, q2, p2))
            || (abs(d3) <= eps && onSegment(p1, p2, q1))
            || (abs(d4) <= eps && onSegment(p1, p2, q2))
    }

    private static func onSegment(_ a: Point2, _ b: Point2, _ p: Point2) -> Bool {
        let t: Float = 1e-6
        return p.x >= min(a.x, b.x) - t && p.x <= max(a.x, b.x) + t
            && p.y >= min(a.y, b.y) - t && p.y <= max(a.y, b.y) + t
    }

    // MARK: Triangulation

    /// Ear-clipping triangulation of a simple polygon (convex or concave, any winding).
    /// Returns indices into `points`; every triangle is counter-clockwise in (x, y).
    /// Empty for fewer than 3 points or zero area.
    public static func triangulate(_ points: [Point2]) -> [UInt32] {
        let n = points.count
        guard n >= 3 else { return [] }
        let a = signedArea(points)
        guard abs(a) > eps else { return [] }

        // Work on a counter-clockwise index list.
        var idx: [Int] = a > 0 ? Array(0..<n) : Array((0..<n).reversed())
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
                if isEar(points, idx, ip, ic, inx) {
                    out.append(contentsOf: [UInt32(ip), UInt32(ic), UInt32(inx)])
                    idx.remove(at: k)
                    clipped = true
                    break
                }
            }
            if !clipped {
                // Numerical trouble: drop a degenerate corner if there is one, else fan the rest.
                if let k = idx.indices.first(where: { k in
                    let pa = points[idx[(k + idx.count - 1) % idx.count]]
                    let pb = points[idx[k]]
                    let pc = points[idx[(k + 1) % idx.count]]
                    return abs(Vec.cross(pa, pb, pc)) <= 1e-10
                }) {
                    idx.remove(at: k)
                    continue
                }
                for k in 1..<(idx.count - 1) {
                    out.append(contentsOf: [UInt32(idx[0]), UInt32(idx[k]), UInt32(idx[k + 1])])
                }
                idx.removeAll()
            }
        }
        if idx.count == 3, abs(Vec.cross(points[idx[0]], points[idx[1]], points[idx[2]])) > eps {
            out.append(contentsOf: [UInt32(idx[0]), UInt32(idx[1]), UInt32(idx[2])])
        }
        return out
    }

    private static func isEar(_ pts: [Point2], _ idx: [Int], _ ip: Int, _ ic: Int, _ inx: Int) -> Bool {
        let a = pts[ip]
        let b = pts[ic]
        let c = pts[inx]
        if Vec.cross(a, b, c) <= eps { return false } // reflex or collinear corner
        for j in idx where j != ip && j != ic && j != inx {
            let p = pts[j]
            // Points identical to a corner don't block the ear.
            if p == a || p == b || p == c { continue }
            if pointInTriangle(p, a, b, c) { return false }
        }
        return true
    }

    private static func pointInTriangle(_ p: Point2, _ a: Point2, _ b: Point2, _ c: Point2) -> Bool {
        Vec.cross(a, b, p) >= -eps && Vec.cross(b, c, p) >= -eps && Vec.cross(c, a, p) >= -eps
    }

    /// Sum of (signed, CCW-positive) triangle areas; for tests / sanity checks.
    public static func triangulatedArea(_ points: [Point2], _ triangles: [UInt32]) -> Double {
        var sum = 0.0
        var t = 0
        while t + 2 < triangles.count {
            sum += Vec.cross(points[Int(triangles[t])], points[Int(triangles[t + 1])], points[Int(triangles[t + 2])]) / 2
            t += 3
        }
        return sum
    }

    // MARK: Edges

    /// Outward unit normal of every edge i (points[i] -> points[i+1]), for either winding.
    public static func outwardNormals(_ points: [Point2]) -> [Point2] {
        let n = points.count
        guard n >= 3 else { return [] }
        let sign: Float = signedArea(points) >= 0 ? 1 : -1
        return (0..<n).map { i in
            let d = points[(i + 1) % n] - points[i]
            let len = max(Vec.length(d), 1e-9)
            // For a CCW polygon the outward normal of direction (dx, dy) is (dy, -dx).
            return Point2(d.y, -d.x) * (sign / len)
        }
    }

    /// Front edges: edges whose outward normal faces `viewer` with cos >= `minCos`.
    /// If no edge qualifies, the edge facing the viewer most is used.
    public static func frontEdges(_ points: [Point2], viewer: Point2, minCos: Float) -> [Bool] {
        let n = points.count
        guard n >= 3 else { return Array(repeating: false, count: n) }
        let normals = outwardNormals(points)
        let cosines: [Float] = (0..<n).map { i in
            let mid = (points[i] + points[(i + 1) % n]) * 0.5
            let toViewer = viewer - mid
            let len = max(Vec.length(toViewer), 1e-6)
            let nn = normals[i]
            return (nn.x * toViewer.x + nn.y * toViewer.y) / len
        }
        var front = cosines.map { $0 >= minCos }
        if !front.contains(true), let best = cosines.indices.max(by: { cosines[$0] < cosines[$1] }) {
            front[best] = true
        }
        return front
    }

    // MARK: Countertop mesh

    /// Builds the countertop in anchor-local space (origin = the drawing's first corner).
    ///
    /// - Parameters:
    ///   - points: corners relative to the origin (x = local X, y = local Z), any winding.
    ///   - viewer: camera position in the same 2D space at "Bitti" time; nil = no front band.
    /// - Returns: top face at y = `topOffset` (one plane, every normal exactly +y, every triangle
    ///   counter-clockwise seen from +y; UV = `TextureFrame` coordinates / texture size, u along the
    ///   longest edge) and, when `viewer` is given and `bandHeight` > 0, a vertical band under every
    ///   front edge whose UVs continue the top face over the edge.
    ///   - holes: hole outlines in the same space (v5); invalid ones are dropped (`validHoles`).
    public static func buildCounter(
        points: [Point2],
        holes: [[Point2]] = [],
        viewer: Point2?,
        options: CounterGeometryOptions = CounterGeometryOptions()
    ) throws -> CounterGeometry {
        let outline = try validated(points)
        var keptHoles = validHoles(holes, in: outline)
        var triangulation = triangulate(outline: outline, holes: keptHoles)
        if triangulation.indices.count < 3, !keptHoles.isEmpty {
            // Bridging failed (should not happen for valid holes): the countertop without holes.
            keptHoles = []
            triangulation = triangulate(outline: outline, holes: [])
        }
        let triangles = triangulation.indices
        guard triangles.count >= 3 else { throw PolygonError.triangulationFailed }

        let tile = max(options.textureSizeMeters, 0.01)
        let topY = options.topOffset
        let up = Point3(0, 1, 0)
        let frame = TextureFrame.aligned(to: outline)

        var top = MeshData()
        for p in triangulation.points {
            top.positions.append(Point3(p.x, topY, p.y))
            top.normals.append(up)
            top.uvs.append(frame.uv(of: p, tileMeters: tile))
        }
        var t = 0
        while t + 2 < triangles.count {
            top.appendTriangle(triangles[t], triangles[t + 1], triangles[t + 2], facing: up)
            t += 3
        }

        let n = outline.count
        let front: [Bool]
        if let viewer, options.bandHeight > 0 {
            front = frontEdges(outline, viewer: viewer, minCos: options.frontEdgeMinCos)
        } else {
            front = Array(repeating: false, count: n)
        }

        var band = MeshData()
        let normals = outwardNormals(outline)
        let bottomY = topY - options.bandHeight
        for i in 0..<n where front[i] {
            let a = outline[i]
            let b = outline[(i + 1) % n]
            let edgeNormal = normals[i]
            let normal3 = Point3(edgeNormal.x, 0, edgeNormal.y)
            // Unfold the texture over the edge: going down by h continues the top UVs outward by h.
            let unfold = edgeNormal * options.bandHeight
            let base = UInt32(band.positions.count)
            band.positions.append(contentsOf: [
                Point3(a.x, topY, a.y),
                Point3(b.x, topY, b.y),
                Point3(b.x, bottomY, b.y),
                Point3(a.x, bottomY, a.y),
            ])
            band.normals.append(contentsOf: [normal3, normal3, normal3, normal3])
            band.uvs.append(contentsOf: [
                frame.uv(of: a, tileMeters: tile),
                frame.uv(of: b, tileMeters: tile),
                frame.uv(of: b + unfold, tileMeters: tile),
                frame.uv(of: a + unfold, tileMeters: tile),
            ])
            band.appendTriangle(base, base + 1, base + 2, facing: normal3)
            band.appendTriangle(base, base + 2, base + 3, facing: normal3)
        }

        return CounterGeometry(
            outline: outline, textureFrame: frame, frontEdges: front, holes: keptHoles, top: top, band: band
        )
    }
}
