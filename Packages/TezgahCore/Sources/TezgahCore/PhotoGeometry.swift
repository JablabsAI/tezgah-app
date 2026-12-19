import Foundation

// "Gerçekçi fotoğraf" (realistic photo, v4): pure geometry for putting the stone texture into one camera
// image with a plane -> image homography. The app does the pixels with Core Image (CIPerspectiveTransform).

/// 3 x 3 homography, row-major: [x', y', w'] = H * [x, y, 1], result (x' / w', y' / w').
public struct Homography: Equatable, Sendable {
    /// Nine values, row-major.
    public let m: [Double]

    public init?(_ values: [Double]) {
        guard values.count == 9, values.allSatisfy({ $0.isFinite }) else { return nil }
        m = values
    }

    public static let identity = Homography([1, 0, 0, 0, 1, 0, 0, 0, 1])!

    /// Homogeneous w of a point (its sign tells the side of the horizon line).
    public func w(at p: Point2) -> Double {
        m[6] * Double(p.x) + m[7] * Double(p.y) + m[8]
    }

    /// Mapped point; nil on the line at infinity.
    public func apply(_ p: Point2) -> Point2? {
        let x = Double(p.x)
        let y = Double(p.y)
        let w = m[6] * x + m[7] * y + m[8]
        guard abs(w) > 1e-12 else { return nil }
        return Point2(Float((m[0] * x + m[1] * y + m[2]) / w), Float((m[3] * x + m[4] * y + m[5]) / w))
    }

    /// Normalized DLT (Hartley): both point sets are moved to their centroid and scaled to a mean
    /// distance of sqrt(2), the 8 unknowns (h33 = 1) are solved (exactly for 4 points, least squares
    /// for more), then the normalization is undone. nil for fewer than 4 pairs or a degenerate
    /// configuration (3 collinear points among 4).
    public static func estimate(from source: [Point2], to target: [Point2]) -> Homography? {
        let n = source.count
        guard n >= 4, target.count == n else { return nil }
        guard let ts = normalization(source), let tt = normalization(target) else { return nil }
        var ata = [Double](repeating: 0, count: 64)
        var atb = [Double](repeating: 0, count: 8)
        func addRow(_ row: [Double], _ rhs: Double) {
            for i in 0..<8 {
                atb[i] += row[i] * rhs
                for j in 0..<8 { ata[i * 8 + j] += row[i] * row[j] }
            }
        }
        for k in 0..<n {
            let s = ts.apply(source[k])
            let t = tt.apply(target[k])
            let x = s.0, y = s.1, u = t.0, v = t.1
            addRow([x, y, 1, 0, 0, 0, -x * u, -y * u], u)
            addRow([0, 0, 0, x, y, 1, -x * v, -y * v], v)
        }
        guard let h = solve(ata, atb, size: 8) else { return nil }
        // H = T_target^-1 * Hn * T_source
        let hn = [h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7], 1.0]
        let full = multiply(multiply(tt.inverse, hn), ts.matrix)
        guard abs(full[8]) > 1e-15 else { return Homography(full) }
        return Homography(full.map { $0 / full[8] })
    }

    // MARK: Helpers

    /// Similarity transform (scale s, translation) as 3 x 3 + inverse.
    private struct Normalization {
        let scale: Double
        let cx: Double
        let cy: Double
        var matrix: [Double] { [scale, 0, -scale * cx, 0, scale, -scale * cy, 0, 0, 1] }
        var inverse: [Double] { [1 / scale, 0, cx, 0, 1 / scale, cy, 0, 0, 1] }
        func apply(_ p: Point2) -> (Double, Double) {
            ((Double(p.x) - cx) * scale, (Double(p.y) - cy) * scale)
        }
    }

    private static func normalization(_ points: [Point2]) -> Normalization? {
        let n = Double(points.count)
        var cx = 0.0
        var cy = 0.0
        for p in points {
            cx += Double(p.x)
            cy += Double(p.y)
        }
        cx /= n
        cy /= n
        var meanDistance = 0.0
        for p in points {
            let dx = Double(p.x) - cx
            let dy = Double(p.y) - cy
            meanDistance += (dx * dx + dy * dy).squareRoot()
        }
        meanDistance /= n
        guard meanDistance > 1e-12 else { return nil }
        return Normalization(scale: 2.0.squareRoot() / meanDistance, cx: cx, cy: cy)
    }

    private static func multiply(_ a: [Double], _ b: [Double]) -> [Double] {
        var out = [Double](repeating: 0, count: 9)
        for r in 0..<3 {
            for c in 0..<3 {
                out[r * 3 + c] = a[r * 3] * b[c] + a[r * 3 + 1] * b[3 + c] + a[r * 3 + 2] * b[6 + c]
            }
        }
        return out
    }

    /// Gaussian elimination with partial pivoting; nil when (nearly) singular.
    static func solve(_ matrix: [Double], _ rhs: [Double], size n: Int) -> [Double]? {
        var a = matrix
        var b = rhs
        var scale = 0.0
        for value in a { scale = max(scale, abs(value)) }
        guard scale > 0 else { return nil }
        for col in 0..<n {
            var pivot = col
            for r in (col + 1)..<max(n, col + 1) where abs(a[r * n + col]) > abs(a[pivot * n + col]) {
                pivot = r
            }
            guard abs(a[pivot * n + col]) > 1e-10 * scale else { return nil }
            if pivot != col {
                for c in 0..<n { a.swapAt(col * n + c, pivot * n + c) }
                b.swapAt(col, pivot)
            }
            let p = a[col * n + col]
            for r in 0..<n where r != col {
                let f = a[r * n + col] / p
                guard f != 0 else { continue }
                for c in col..<n { a[r * n + c] -= f * a[col * n + c] }
                b[r] -= f * b[col]
            }
        }
        var x = [Double](repeating: 0, count: n)
        for i in 0..<n {
            x[i] = b[i] / a[i * n + i]
            guard x[i].isFinite else { return nil }
        }
        return x
    }
}

public extension PinholeCamera {
    /// Distance of a world point in front of the camera along the viewing direction (negative behind).
    func depth(of world: Point3) -> Float {
        -Vec.dot(world - position, back)
    }

    /// Image pixel (u right, v down; inverse of `rayDirection`) and depth of a world point; nil when
    /// the point is not at least `near` meters in front of the camera.
    func project(_ world: Point3, near: Float = 0.01) -> (pixel: Point2, depth: Float)? {
        let d = world - position
        let xc = Vec.dot(d, right)
        let yc = Vec.dot(d, up)
        let depth = -Vec.dot(d, back)
        guard depth > near, depth.isFinite else { return nil }
        return (Point2(cx + fx * xc / depth, cy - fy * yc / depth), depth)
    }
}

/// Why the realistic photo cannot be made from this frame.
public enum PhotoPlanError: Error, Equatable, Sendable {
    /// (Part of) the countertop is behind / too close to the camera and cannot be clipped away.
    case behindCamera
    /// The countertop is not in the picture.
    case outOfView
    /// Degenerate outline / homography.
    case degenerate
}

/// Where the stone goes in one camera image.
public struct PhotoPlan: Equatable, Sendable {
    /// Countertop outline in image pixels (y down), clipped to the part in front of the camera.
    public let imagePolygon: [Point2]
    /// Texture placement on the plane (may differ from the live mesh's frame, see `PhotoGeometry.plan`).
    public let frame: TextureFrame
    /// Texture rectangle in `frame` coordinates (meters): uMin...uMax x vMin...vMax.
    public let uMin: Float
    public let uMax: Float
    public let vMin: Float
    public let vMax: Float
    /// Image pixels (y down) of the rectangle corners (uMin, vMin), (uMax, vMin), (uMax, vMax), (uMin, vMax).
    public let rectCorners: [Point2]
    /// Plane (frame u, v in meters) -> image pixels; the map Core Image applies with the four corners.
    public let homography: Homography
    /// A point inside the countertop and inside the image (pixels), e.g. the SAM prompt; nil if none.
    public let interiorPixel: Point2?
    /// Image pixels per meter at the closest corner (the texture needs no more resolution than this).
    public let maxPixelsPerMeter: Float
    /// True when the live mesh's texture frame was kept (same tile phase / direction as on screen).
    public let usesStoneFrame: Bool
}

/// Pure geometry of the realistic photo.
public enum PhotoGeometry {
    /// Countertop on the horizontal plane y = `origin.y`; `outline` / `stoneFrame` are anchor-local
    /// (x = world x - origin.x, y = world z - origin.z), as in `CounterGeometry`.
    ///
    /// The outline is clipped to the half-plane at least `near` m in front of the camera. The texture
    /// rectangle is the outline's bounding box in the stone's own frame (seams parallel to the edges,
    /// like the live mesh) plus `padding`; when one of its corners falls behind the camera (a rectangle
    /// can stick out behind the viewer even if the countertop does not), a frame whose v axis follows
    /// the camera's horizontal viewing direction is used instead: depth then only depends on v, so the
    /// rectangle's nearest corner is as near as the outline's nearest point.
    public static func plan(
        outline: [Point2],
        stoneFrame: TextureFrame,
        origin: Point3,
        camera: PinholeCamera,
        imageWidth: Float,
        imageHeight: Float,
        near: Float = 0.1,
        padding: Float = 0.02
    ) throws -> PhotoPlan {
        guard outline.count >= 3, imageWidth > 0, imageHeight > 0 else { throw PhotoPlanError.degenerate }
        func world(_ p: Point2) -> Point3 { Point3(origin.x + p.x, origin.y, origin.z + p.y) }

        let clipped = clip(outline) { camera.depth(of: world($0)) - near }
        guard clipped.count >= 3, PolygonBuilder.area(clipped) > PolygonBuilder.minimumArea else {
            throw PhotoPlanError.behindCamera
        }
        var imagePolygon: [Point2] = []
        var maxPpm: Float = 0
        for p in clipped {
            // Clipped points lie at depth >= near (up to rounding): project with a little slack.
            guard let projected = camera.project(world(p), near: near * 0.5) else { throw PhotoPlanError.behindCamera }
            imagePolygon.append(projected.pixel)
            maxPpm = max(maxPpm, max(camera.fx, camera.fy) / projected.depth)
        }
        guard overlapsImage(imagePolygon, width: imageWidth, height: imageHeight) else { throw PhotoPlanError.outOfView }

        // Camera-aligned frame: u across the view, v along the horizontal viewing direction.
        let forward = Point2(-camera.back.x, -camera.back.z)
        let cameraAxisU = Vec.length(forward) > 1e-4 ? Point2(forward.y, -forward.x) : stoneFrame.axisU
        let candidates: [(TextureFrame, Float, Bool)] = [
            (TextureFrame.bounding(clipped, axisU: stoneFrame.axisU), padding, true),
            (TextureFrame.bounding(clipped, axisU: stoneFrame.axisU), 0, true),
            (TextureFrame.bounding(clipped, axisU: cameraAxisU), padding, false),
            (TextureFrame.bounding(clipped, axisU: cameraAxisU), 0, false),
        ]
        for (candidate, pad, isStone) in candidates {
            // Keep the live mesh's tile phase when its axes are used (same origin -> same seams).
            let frame = isStone ? stoneFrame : candidate
            var uMin = Float.greatestFiniteMagnitude
            var vMin = Float.greatestFiniteMagnitude
            var uMax = -Float.greatestFiniteMagnitude
            var vMax = -Float.greatestFiniteMagnitude
            for p in clipped {
                let c = frame.coordinates(of: p)
                uMin = min(uMin, c.x)
                uMax = max(uMax, c.x)
                vMin = min(vMin, c.y)
                vMax = max(vMax, c.y)
            }
            uMin -= pad
            vMin -= pad
            uMax += pad
            vMax += pad
            let rect = [Point2(uMin, vMin), Point2(uMax, vMin), Point2(uMax, vMax), Point2(uMin, vMax)]
            var corners: [Point2] = []
            for c in rect {
                guard let projected = camera.project(world(frame.point(u: c.x, v: c.y)), near: near * 0.5) else { break }
                corners.append(projected.pixel)
            }
            guard corners.count == 4 else { continue }
            guard let homography = Homography.estimate(from: rect, to: corners) else { continue }
            return PhotoPlan(
                imagePolygon: imagePolygon,
                frame: frame,
                uMin: uMin,
                uMax: uMax,
                vMin: vMin,
                vMax: vMax,
                rectCorners: corners,
                homography: homography,
                interiorPixel: interiorPixel(of: clipped, project: { camera.project(world($0), near: near * 0.5)?.pixel },
                                             width: imageWidth, height: imageHeight),
                maxPixelsPerMeter: maxPpm,
                usesStoneFrame: isStone
            )
        }
        throw PhotoPlanError.behindCamera
    }

    /// Sutherland-Hodgman: the part of the polygon where `value(p) >= 0` (`value` affine in p).
    public static func clip(_ polygon: [Point2], keep value: (Point2) -> Float) -> [Point2] {
        let n = polygon.count
        guard n >= 3 else { return [] }
        var out: [Point2] = []
        for i in 0..<n {
            let a = polygon[i]
            let b = polygon[(i + 1) % n]
            let va = value(a)
            let vb = value(b)
            if va >= 0 { out.append(a) }
            if (va >= 0) != (vb >= 0) {
                let t = va / (va - vb)
                out.append(a + (b - a) * t)
            }
        }
        return PolygonBuilder.removeDuplicates(out, minDistance: 1e-5)
    }

    /// Any part of the polygon's bounding box inside the image.
    static func overlapsImage(_ points: [Point2], width: Float, height: Float) -> Bool {
        guard let first = points.first else { return false }
        var lo = first
        var hi = first
        for p in points {
            lo = Point2(min(lo.x, p.x), min(lo.y, p.y))
            hi = Point2(max(hi.x, p.x), max(hi.y, p.y))
        }
        return hi.x > 0 && hi.y > 0 && lo.x < width && lo.y < height
    }

    /// Centroid of the biggest ear-clipping triangle whose centroid lands inside the image
    /// (a triangle centroid is always inside the polygon, also for L / U shapes).
    static func interiorPixel(
        of polygon: [Point2],
        project: (Point2) -> Point2?,
        width: Float,
        height: Float
    ) -> Point2? {
        let triangles = PolygonBuilder.triangulate(polygon)
        var best: (area: Double, pixel: Point2)?
        var t = 0
        while t + 2 < triangles.count {
            let a = polygon[Int(triangles[t])]
            let b = polygon[Int(triangles[t + 1])]
            let c = polygon[Int(triangles[t + 2])]
            t += 3
            let area = abs(Vec.cross(a, b, c)) / 2
            guard let pixel = project((a + b + c) / 3) else { continue }
            guard pixel.x >= 0, pixel.y >= 0, pixel.x < width, pixel.y < height else { continue }
            if best == nil || area > best!.area { best = (area, pixel) }
        }
        return best?.pixel
    }

    /// Texture resolution for the photo: the image needs at most `oversample` x its own pixels per
    /// meter (more only aliases the speckles), never more than the texture has, at least `minimum`.
    public static func texturePixelsPerMeter(
        native: Float,
        imagePixelsPerMeter: Float,
        oversample: Float = 1.5,
        minimum: Float = 128
    ) -> Float {
        min(native, max(minimum, imagePixelsPerMeter * oversample))
    }

    /// Share of the polygon's cells (cell centers, mask units) that are set in `region`; nil when no
    /// cell center lies inside the polygon. Used to drop a SAM mask that selected something else.
    public static func coverage(of region: BinaryMask, inside polygon: [Point2]) -> Float? {
        guard polygon.count >= 3 else { return nil }
        var lo = polygon[0]
        var hi = polygon[0]
        for p in polygon {
            lo = Point2(min(lo.x, p.x), min(lo.y, p.y))
            hi = Point2(max(hi.x, p.x), max(hi.y, p.y))
        }
        // Clamp before the Int conversion (projected points near the horizon can be huge).
        func cell(_ value: Float, _ limit: Int, _ rule: FloatingPointRoundingRule) -> Int {
            guard value.isFinite else { return value > 0 ? limit : 0 }
            return Int(min(max(value, -1), Float(limit)).rounded(rule))
        }
        let x0 = max(0, cell(lo.x, region.width, .down))
        let y0 = max(0, cell(lo.y, region.height, .down))
        let x1 = min(region.width - 1, cell(hi.x, region.width, .up))
        let y1 = min(region.height - 1, cell(hi.y, region.height, .up))
        guard x0 <= x1, y0 <= y1 else { return nil }
        var inside = 0
        var covered = 0
        for y in y0...y1 {
            for x in x0...x1 where MaskOps.contains(polygon, Point2(Float(x) + 0.5, Float(y) + 0.5)) {
                inside += 1
                if region.cells[y * region.width + x] { covered += 1 }
            }
        }
        guard inside > 0 else { return nil }
        return Float(covered) / Float(inside)
    }

    /// SAM mask for the photo: thresholded component at the prompt WITHOUT hole filling, so things
    /// standing on the countertop stay holes / notches (they remain in front of the stone).
    public static func objectAwareRegion(
        logits: [Float],
        width: Int,
        height: Int,
        prompt: Point2,
        threshold: Float,
        searchRadius: Int
    ) -> BinaryMask? {
        guard logits.count == width * height, width > 0, height > 0, prompt.x.isFinite, prompt.y.isFinite else { return nil }
        let binary = MaskOps.threshold(logits, width: width, height: height, threshold: threshold)
        let x = Int(min(max(prompt.x, -1), Float(width)).rounded(.down))
        let y = Int(min(max(prompt.y, -1), Float(height)).rounded(.down))
        return MaskOps.component(of: binary, nearX: x, y: y, radius: searchRadius)
    }
}

public extension TextureFrame {
    /// Frame with u along `axisU` and the origin at the bounding-box minimum of `outline`.
    static func bounding(_ outline: [Point2], axisU: Point2) -> TextureFrame {
        let unaligned = TextureFrame(origin: Point2(0, 0), axisU: axisU)
        guard !outline.isEmpty else { return unaligned }
        var minU = Float.greatestFiniteMagnitude
        var minV = Float.greatestFiniteMagnitude
        for p in outline {
            let c = unaligned.coordinates(of: p)
            minU = min(minU, c.x)
            minV = min(minV, c.y)
        }
        return TextureFrame(origin: unaligned.point(u: minU, v: minV), axisU: axisU)
    }
}
