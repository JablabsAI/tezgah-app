import Foundation

// v5: coverage tools. One SAM tap only sees the part of the countertop in that frame, so several
// selections are merged on the countertop plane; corners can be dragged afterwards.

/// Union of several outlines on the plane (meters, local 2D).
public struct RegionUnionResult: Equatable, Sendable {
    /// Outline of the biggest connected piece (simplified).
    public let outline: [Point2]
    /// Holes inside that piece (input holes and gaps the regions leave), simplified.
    public let holes: [[Point2]]
    /// Separate pieces in the union (1 = everything connected). Only the biggest is kept.
    public let componentCount: Int
    /// Grid cell size used (m).
    public let cellSize: Float
}

public enum RegionUnion {
    /// Rasterizes the polygons (minus `holes`) on a grid of `cellSize` m, keeps the biggest
    /// 4-connected piece, traces its outline and holes and simplifies them (Douglas-Peucker,
    /// `tolerance` m). The outline runs through boundary cell centers: up to half a cell inside the
    /// exact union. nil when nothing is covered.
    public static func union(
        _ polygons: [[Point2]],
        holes: [[Point2]] = [],
        cellSize: Float = 0.005,
        tolerance: Float = 0.008,
        maxVertices: Int = 40,
        minHoleArea: Double = PolygonBuilder.defaultMinHoleArea,
        maxCells: Int = 2_000_000
    ) -> RegionUnionResult? {
        let valid = polygons.filter { $0.count >= 3 }
        guard !valid.isEmpty, cellSize > 0 else { return nil }
        var lo = Point2(Float.greatestFiniteMagnitude, Float.greatestFiniteMagnitude)
        var hi = Point2(-Float.greatestFiniteMagnitude, -Float.greatestFiniteMagnitude)
        for polygon in valid {
            for p in polygon {
                guard p.x.isFinite, p.y.isFinite else { return nil }
                lo = Point2(min(lo.x, p.x), min(lo.y, p.y))
                hi = Point2(max(hi.x, p.x), max(hi.y, p.y))
            }
        }
        var cell = cellSize
        // Two empty cells around the content so the outer contour never touches the grid border.
        func gridSize(_ c: Float) -> (Int, Int) {
            (Int(((hi.x - lo.x) / c).rounded(.up)) + 4, Int(((hi.y - lo.y) / c).rounded(.up)) + 4)
        }
        var (w, h) = gridSize(cell)
        while w * h > maxCells {
            cell *= 1.5
            (w, h) = gridSize(cell)
        }
        let origin = Point2(lo.x - 2 * cell, lo.y - 2 * cell)
        func center(_ x: Int, _ y: Int) -> Point2 {
            Point2(origin.x + (Float(x) + 0.5) * cell, origin.y + (Float(y) + 0.5) * cell)
        }
        var grid = BinaryMask(width: w, height: h)
        for y in 0..<h {
            for x in 0..<w {
                let p = center(x, y)
                guard valid.contains(where: { MaskOps.contains($0, p) }) else { continue }
                if holes.contains(where: { $0.count >= 3 && MaskOps.contains($0, p) }) { continue }
                grid.cells[y * w + x] = true
            }
        }
        // Biggest 4-connected piece.
        var taken = BinaryMask(width: w, height: h)
        var pieces = 0
        var biggest: BinaryMask?
        var biggestCount = 0
        for i in 0..<grid.cells.count where grid.cells[i] && !taken.cells[i] {
            let piece = MaskOps.component(of: grid, atX: i % w, y: i / w)
            var count = 0
            for j in 0..<piece.cells.count where piece.cells[j] {
                taken.cells[j] = true
                count += 1
            }
            pieces += 1
            if count > biggestCount {
                biggestCount = count
                biggest = piece
            }
        }
        guard let piece = biggest, biggestCount > 0 else { return nil }

        func toMeters(_ contour: [Point2]) -> [Point2] {
            // traceContour returns cell centers (x + 0.5, y + 0.5) in cell units.
            contour.map { Point2(origin.x + $0.x * cell, origin.y + $0.y * cell) }
        }
        let filled = MaskOps.fillHoles(piece)
        let contour = MaskOps.traceContour(filled)
        guard contour.count >= 3 else { return nil }
        let outline = toMeters(MaskOps.simplifyToRange(
            contour, tolerance: tolerance / cell, minVertices: 3, maxVertices: maxVertices
        ))
        guard outline.count >= 3 else { return nil }
        var holeOutlines: [[Point2]] = []
        for hole in MaskOps.holeRegions(component: piece, filled: filled) {
            let traced = MaskOps.traceContour(hole)
            guard traced.count >= 3 else { continue }
            let simplified = toMeters(MaskOps.simplifyToRange(
                traced, tolerance: tolerance / cell, minVertices: 3, maxVertices: maxVertices
            ))
            // Traced through hole cell centers: the hole is half a cell smaller; area check with that.
            guard simplified.count >= 3, PolygonBuilder.area(simplified) >= minHoleArea else { continue }
            holeOutlines.append(simplified)
        }
        return RegionUnionResult(outline: outline, holes: holeOutlines, componentCount: pieces, cellSize: cell)
    }
}

/// Corner editing of a drawn / suggested outline (v5).
public enum PolygonEditing {
    /// Index of the corner nearest to `point` within `maxDistance` (same units), nil if none.
    public static func nearestCorner(_ corners: [Point2?], to point: Point2, maxDistance: Float) -> Int? {
        var best: Int?
        var bestDistance = maxDistance
        for (i, corner) in corners.enumerated() {
            guard let corner else { continue }
            let d = Vec.distance(corner, point)
            if d <= bestDistance {
                bestDistance = d
                best = i
            }
        }
        return best
    }

    /// The outline with corner `index` at `position`; nil when that would make the outline unusable
    /// (edges crossing, no area). Indices stay stable (no cleaning).
    public static func moveCorner(_ outline: [Point2], index: Int, to position: Point2) -> [Point2]? {
        guard outline.indices.contains(index), position.x.isFinite, position.y.isFinite else { return nil }
        var moved = outline
        moved[index] = position
        guard moved.count >= 3 else { return moved }
        guard PolygonBuilder.area(moved) >= PolygonBuilder.minimumArea, !PolygonBuilder.isSelfIntersecting(moved) else {
            return nil
        }
        return moved
    }
}
