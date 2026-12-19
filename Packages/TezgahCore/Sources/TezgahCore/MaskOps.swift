import Foundation

/// A binary mask, row-major, `width` x `height` cells (y down).
public struct BinaryMask: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public var cells: [Bool]

    public init(width: Int, height: Int, cells: [Bool]) {
        precondition(cells.count == width * height, "mask size mismatch")
        self.width = width
        self.height = height
        self.cells = cells
    }

    public init(width: Int, height: Int) {
        self.init(width: width, height: height, cells: [Bool](repeating: false, count: width * height))
    }

    public subscript(x: Int, y: Int) -> Bool {
        get { cells[y * width + x] }
        set { cells[y * width + x] = newValue }
    }

    public func contains(x: Int, y: Int) -> Bool {
        x >= 0 && x < width && y >= 0 && y < height && cells[y * width + x]
    }

    /// Number of set cells.
    public var count: Int {
        var n = 0
        for c in cells where c { n += 1 }
        return n
    }
}

/// Result of `MaskOps.extract`: simplified outline (mask cell coordinates, cell centers at
/// x + 0.5 / y + 0.5), the filled region and its cell count.
public struct MaskExtraction: Equatable, Sendable {
    public let outline: [Point2]
    public let region: BinaryMask
    public let cellCount: Int
    /// v5 diagnostics / holes. Set cells of the whole thresholded mask (all components).
    public var maskCells: Int = 0
    /// 4-connected components of the thresholded mask (1 = only the tapped region).
    public var componentCount: Int = 0
    /// Cells of the tapped component before hole filling (`cellCount` - this = hole cells).
    public var componentCells: Int = 0
    /// Holes of the tapped component with at least `holeMinCells` cells, simplified outlines in mask
    /// cells (cell centers of the hole). Empty when hole keeping is off.
    public var holes: [[Point2]] = []
    /// Holes smaller than `holeMinCells` (noise, dropped).
    public var droppedHoles: Int = 0
    /// Shoelace area of the simplified outline / filled cells: < ~0.9 means the simplification (or
    /// the 4...12 corner limit) cut away part of the region (diagnostics, hypothesis (b)).
    public var outlineCoverage: Float = 0
}

/// Mask -> outline polygon for the one-tap selection (pure Swift; ported from Android `MaskOps.kt`).
/// Points are `Point2` in mask cell units (not meters here).
public enum MaskOps {
    // MARK: Threshold / components

    /// Cells whose logit is above `threshold` (strictly greater).
    public static func threshold(_ logits: [Float], width: Int, height: Int, threshold: Float) -> BinaryMask {
        precondition(logits.count == width * height, "logits size mismatch")
        var cells = [Bool](repeating: false, count: width * height)
        for i in 0..<cells.count {
            cells[i] = logits[i] > threshold
        }
        return BinaryMask(width: width, height: height, cells: cells)
    }

    /// 4-connected component containing (x, y); an empty mask if that cell is not set.
    public static func component(of mask: BinaryMask, atX sx: Int, y sy: Int) -> BinaryMask {
        let w = mask.width
        let h = mask.height
        var comp = BinaryMask(width: w, height: h)
        guard mask.contains(x: sx, y: sy) else { return comp }
        var stack: [Int] = [sy * w + sx]
        comp.cells[sy * w + sx] = true
        while let i = stack.popLast() {
            let x = i % w
            let y = i / w
            if x > 0 { push(i - 1, mask: mask, seen: &comp, stack: &stack) }
            if x < w - 1 { push(i + 1, mask: mask, seen: &comp, stack: &stack) }
            if y > 0 { push(i - w, mask: mask, seen: &comp, stack: &stack) }
            if y < h - 1 { push(i + w, mask: mask, seen: &comp, stack: &stack) }
        }
        return comp
    }

    private static func push(_ j: Int, mask: BinaryMask, seen: inout BinaryMask, stack: inout [Int]) {
        guard mask.cells[j], !seen.cells[j] else { return }
        seen.cells[j] = true
        stack.append(j)
    }

    /// The component under (x, y); if that cell is off, the component of the nearest set cell
    /// within `radius` cells. nil if nothing is close.
    public static func component(of mask: BinaryMask, nearX sx: Int, y sy: Int, radius: Int) -> BinaryMask? {
        let w = mask.width
        let h = mask.height
        var best = -1
        var bestD = Int.max
        let y0 = max(sy - radius, 0)
        let y1 = min(sy + radius, h - 1)
        let x0 = max(sx - radius, 0)
        let x1 = min(sx + radius, w - 1)
        guard y0 <= y1, x0 <= x1 else { return nil }
        for y in y0...y1 {
            for x in x0...x1 where mask.cells[y * w + x] {
                let d = (x - sx) * (x - sx) + (y - sy) * (y - sy)
                if d < bestD && d <= radius * radius {
                    bestD = d
                    best = y * w + x
                }
            }
        }
        guard best >= 0 else { return nil }
        return component(of: mask, atX: best % w, y: best / w)
    }

    /// Fills holes: unset cells not 4-connected to the border become set.
    public static func fillHoles(_ mask: BinaryMask) -> BinaryMask {
        let w = mask.width
        let h = mask.height
        guard w > 0, h > 0 else { return mask }
        let inverse = BinaryMask(width: w, height: h, cells: mask.cells.map { !$0 })
        var outside = BinaryMask(width: w, height: h)
        var stack: [Int] = []
        func seed(_ i: Int) {
            if inverse.cells[i] && !outside.cells[i] {
                outside.cells[i] = true
                stack.append(i)
            }
        }
        for x in 0..<w {
            seed(x)
            seed((h - 1) * w + x)
        }
        for y in 0..<h {
            seed(y * w)
            seed(y * w + w - 1)
        }
        while let i = stack.popLast() {
            let x = i % w
            let y = i / w
            if x > 0 { push(i - 1, mask: inverse, seen: &outside, stack: &stack) }
            if x < w - 1 { push(i + 1, mask: inverse, seen: &outside, stack: &stack) }
            if y > 0 { push(i - w, mask: inverse, seen: &outside, stack: &stack) }
            if y < h - 1 { push(i + w, mask: inverse, seen: &outside, stack: &stack) }
        }
        return BinaryMask(width: w, height: h, cells: outside.cells.map { !$0 })
    }

    // MARK: Contour

    // Moore neighborhood, clockwise on screen (y down), starting west.
    private static let dxs = [-1, -1, 0, 1, 1, 1, 0, -1]
    private static let dys = [0, -1, -1, -1, 0, 1, 1, 1]

    private static func directionIndex(_ dx: Int, _ dy: Int) -> Int {
        for d in 0..<8 where dxs[d] == dx && dys[d] == dy {
            return d
        }
        return 0
    }

    /// Outer boundary of the (single) region by Moore-neighbor tracing, as cell centers
    /// (x + 0.5, y + 0.5), clockwise on screen. Empty if the mask is empty.
    public static func traceContour(_ mask: BinaryMask) -> [Point2] {
        let w = mask.width
        guard let start = mask.cells.firstIndex(of: true) else { return [] }
        let sx = start % w
        let sy = start / w
        var out: [Point2] = [Point2(Float(sx) + 0.5, Float(sy) + 0.5)]
        var px = sx
        var py = sy
        var back = 0 // west of the start is background (raster scan order)
        var firstMove = -1
        let maxSteps = 4 * mask.width * mask.height + 8
        for _ in 0..<maxSteps {
            var found = -1
            for i in 1...8 {
                let d = (back + i) % 8
                if mask.contains(x: px + dxs[d], y: py + dys[d]) {
                    found = d
                    break
                }
            }
            if found < 0 { return out } // isolated cell
            let nx = px + dxs[found]
            let ny = py + dys[found]
            if px == sx && py == sy {
                if firstMove < 0 {
                    firstMove = found
                } else if found == firstMove {
                    break // back at the start, leaving the same way: closed
                }
            }
            // New backtrack: the background cell examined just before the found one, seen from (nx, ny).
            let bd = (found + 7) % 8
            back = directionIndex(px + dxs[bd] - nx, py + dys[bd] - ny)
            px = nx
            py = ny
            if px == sx && py == sy { continue }
            out.append(Point2(Float(px) + 0.5, Float(py) + 0.5))
        }
        return out
    }

    // MARK: Douglas-Peucker

    static func segmentDistance(_ p: Point2, _ a: Point2, _ b: Point2) -> Float {
        let v = b - a
        let l2 = v.x * v.x + v.y * v.y
        if l2 < 1e-12 { return Vec.length(p - a) }
        let t = min(max(((p.x - a.x) * v.x + (p.y - a.y) * v.y) / l2, 0), 1)
        return Vec.length(p - (a + t * v))
    }

    /// Open polyline simplification (keeps both ends).
    public static func simplifyOpen(_ points: [Point2], tolerance: Float) -> [Point2] {
        guard points.count >= 3 else { return points }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack: [(Int, Int)] = [(0, points.count - 1)]
        while let range = stack.popLast() {
            let (s, e) = range
            var maxD: Float = -1
            var index = -1
            if e - s >= 2 {
                for i in (s + 1)..<e {
                    let d = segmentDistance(points[i], points[s], points[e])
                    if d > maxD {
                        maxD = d
                        index = i
                    }
                }
            }
            if index >= 0 && maxD > tolerance {
                keep[index] = true
                stack.append((s, index))
                stack.append((index, e))
            }
        }
        var out: [Point2] = []
        for (i, p) in points.enumerated() where keep[i] {
            out.append(p)
        }
        return out
    }

    /// Closed polygon simplification: split at two mutually far points, simplify both halves.
    public static func simplifyClosed(_ points: [Point2], tolerance: Float) -> [Point2] {
        guard points.count >= 4 else { return points }
        let a = farthest(points, from: points[0])
        let b = farthest(points, from: points[a])
        let i0 = min(a, b)
        let i1 = max(a, b)
        guard i0 != i1 else { return points }
        let first = simplifyOpen(Array(points[i0...i1]), tolerance: tolerance)
        let second = simplifyOpen(Array(points[i1...]) + Array(points[...i0]), tolerance: tolerance)
        return Array(first.dropLast()) + Array(second.dropLast())
    }

    private static func farthest(_ points: [Point2], from origin: Point2) -> Int {
        var best = 0
        var bestD: Float = -1
        for (i, p) in points.enumerated() {
            let d = (p.x - origin.x) * (p.x - origin.x) + (p.y - origin.y) * (p.y - origin.y)
            if d > bestD {
                bestD = d
                best = i
            }
        }
        return best
    }

    /// Simplifies a closed contour to `minVertices...maxVertices` corners when possible: starts at
    /// `tolerance`, grows it while there are too many corners, shrinks it while there are too few.
    public static func simplifyToRange(
        _ points: [Point2],
        tolerance: Float,
        minVertices: Int,
        maxVertices: Int
    ) -> [Point2] {
        var t = tolerance
        var result = simplifyClosed(points, tolerance: t)
        var guardCount = 0
        while result.count > maxVertices && guardCount < 40 {
            guardCount += 1
            t *= 1.3
            result = simplifyClosed(points, tolerance: t)
        }
        guardCount = 0
        while result.count < minVertices && t > 0.3 && guardCount < 20 {
            guardCount += 1
            t *= 0.7
            let finer = simplifyClosed(points, tolerance: t)
            if finer.count > maxVertices { break }
            result = finer
        }
        return result
    }

    // MARK: Polygon helpers (mask units)

    /// Even-odd point in polygon test.
    public static func contains(_ polygon: [Point2], _ p: Point2) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let a = polygon[i]
            let b = polygon[j]
            if (a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    /// Distance from `p` to the polygon (0 inside).
    public static func distance(from p: Point2, to polygon: [Point2]) -> Float {
        guard polygon.count >= 3 else { return .greatestFiniteMagnitude }
        if contains(polygon, p) { return 0 }
        var best = Float.greatestFiniteMagnitude
        for i in 0..<polygon.count {
            best = min(best, segmentDistance(p, polygon[i], polygon[(i + 1) % polygon.count]))
        }
        return best
    }

    // MARK: Pipeline

    /// threshold -> component at the tap (or the nearest within `searchRadius`) -> hole filling ->
    /// contour -> Douglas-Peucker to `minVertices...maxVertices`. nil if nothing usable.
    public static func extract(
        logits: [Float],
        width: Int,
        height: Int,
        tap: Point2,
        thresholdLogit: Float,
        searchRadius: Int,
        tolerance: Float,
        minVertices: Int,
        maxVertices: Int,
        holeMinCells: Int = 0,
        holeTolerance: Float = 1.0,
        holeMaxVertices: Int = 10
    ) -> MaskExtraction? {
        guard logits.count == width * height, width > 0, height > 0 else { return nil }
        guard tap.x.isFinite, tap.y.isFinite else { return nil }
        let binary = threshold(logits, width: width, height: height, threshold: thresholdLogit)
        // Clamp before Int conversion (huge values would trap); off-mask taps find nothing nearby.
        let tx = Int(min(max(tap.x, -1), Float(width)).rounded(.down))
        let ty = Int(min(max(tap.y, -1), Float(height)).rounded(.down))
        guard let comp = component(of: binary, nearX: tx, y: ty, radius: searchRadius) else { return nil }
        let filled = fillHoles(comp)
        let n = filled.count
        guard n > 0 else { return nil }
        let contour = traceContour(filled)
        guard contour.count >= 3 else { return nil }
        let outline = simplifyToRange(contour, tolerance: tolerance, minVertices: minVertices, maxVertices: maxVertices)
        guard outline.count >= 3 else { return nil }
        var result = MaskExtraction(outline: outline, region: filled, cellCount: n)
        result.maskCells = binary.count
        result.componentCount = componentCount(binary)
        result.componentCells = comp.count
        result.outlineCoverage = Float(PolygonBuilder.area(outline)) / Float(n)
        if holeMinCells > 0 {
            let holeMasks = holeRegions(component: comp, filled: filled)
            for hole in holeMasks {
                guard hole.count >= holeMinCells else {
                    result.droppedHoles += 1
                    continue
                }
                let contour = traceContour(hole)
                guard contour.count >= 3 else {
                    result.droppedHoles += 1
                    continue
                }
                let simplified = simplifyToRange(contour, tolerance: holeTolerance, minVertices: 3, maxVertices: holeMaxVertices)
                if simplified.count >= 3, PolygonBuilder.area(simplified) > 0 {
                    result.holes.append(simplified)
                } else {
                    result.droppedHoles += 1
                }
            }
        }
        return result
    }

    // MARK: Components / holes (v5)

    /// Number of 4-connected components of the set cells.
    public static func componentCount(_ mask: BinaryMask) -> Int {
        var seen = BinaryMask(width: mask.width, height: mask.height)
        var count = 0
        for i in 0..<mask.cells.count where mask.cells[i] && !seen.cells[i] {
            count += 1
            var stack = [i]
            seen.cells[i] = true
            while let j = stack.popLast() {
                let x = j % mask.width
                let y = j / mask.width
                if x > 0 { push(j - 1, mask: mask, seen: &seen, stack: &stack) }
                if x < mask.width - 1 { push(j + 1, mask: mask, seen: &seen, stack: &stack) }
                if y > 0 { push(j - mask.width, mask: mask, seen: &seen, stack: &stack) }
                if y < mask.height - 1 { push(j + mask.width, mask: mask, seen: &seen, stack: &stack) }
            }
        }
        return count
    }

    /// Holes of a component = cells set in `filled` (= `fillHoles(component)`) but not in
    /// `component`, one mask per 4-connected hole.
    public static func holeRegions(component: BinaryMask, filled: BinaryMask) -> [BinaryMask] {
        let w = component.width
        let h = component.height
        guard filled.width == w, filled.height == h else { return [] }
        let holeCells = BinaryMask(width: w, height: h, cells: zip(filled.cells, component.cells).map { $0 && !$1 })
        var taken = BinaryMask(width: w, height: h)
        var holes: [BinaryMask] = []
        for i in 0..<holeCells.cells.count where holeCells.cells[i] && !taken.cells[i] {
            let hole = self.component(of: holeCells, atX: i % w, y: i / w)
            for j in 0..<hole.cells.count where hole.cells[j] { taken.cells[j] = true }
            holes.append(hole)
        }
        return holes
    }
}
