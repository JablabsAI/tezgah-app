import XCTest
import TezgahCore

/// Ported from Android `SamTest.kt` (MaskOpsTest); expected values checked by hand / with a Python mirror.
final class SamMaskOpsTests: XCTestCase {
    private func rectMask(_ w: Int, _ h: Int, _ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> BinaryMask {
        var m = BinaryMask(width: w, height: h)
        for y in 0..<h {
            for x in 0..<w where x >= x0 && x < x1 && y >= y0 && y < y1 {
                m[x, y] = true
            }
        }
        return m
    }

    func testThresholdIsStrict() {
        let m = MaskOps.threshold([-1, 0, 0.5, 3], width: 2, height: 2, threshold: 0)
        XCTAssertEqual(m.cells, [false, false, true, true])
    }

    func testComponentPicksTappedRegionOnly() {
        let w = 20
        let h = 10
        var m = rectMask(w, h, 1, 1, 5, 5) // 16 cells
        for y in 2...6 {
            for x in 10...15 { m[x, y] = true } // 30 cells
        }
        let c = MaskOps.component(of: m, atX: 12, y: 3)
        XCTAssertEqual(c.count, 30)
        XCTAssertFalse(c[2, 2])
        XCTAssertEqual(MaskOps.component(of: m, atX: 7, y: 7).count, 0)
        // Off-mask tap next to a region: nearest region within the radius ((4, 2) at distance 2).
        XCTAssertEqual(MaskOps.component(of: m, nearX: 6, y: 2, radius: 2)?.count, 16)
        XCTAssertNil(MaskOps.component(of: m, nearX: 8, y: 8, radius: 1))
    }

    func testHolesAreFilled() {
        let w = 10
        var m = rectMask(w, 10, 2, 2, 8, 8) // 36 cells
        m[4, 4] = false
        m[5, 4] = false
        XCTAssertEqual(MaskOps.fillHoles(m).count, 36)
        // A notch open to the outside is not a hole.
        m[5, 2] = false
        XCTAssertEqual(MaskOps.fillHoles(m).count, 35)
    }

    func testContourOfRectangleSimplifiesToFourCorners() {
        let m = rectMask(64, 64, 10, 20, 50, 40)
        let contour = MaskOps.traceContour(m)
        // Boundary cells of a 40 x 20 rectangle.
        XCTAssertEqual(contour.count, 2 * 40 + 2 * 20 - 4)
        let s = MaskOps.simplifyClosed(contour, tolerance: 1)
        XCTAssertEqual(s.count, 4)
        let xs = s.map { $0.x }.sorted()
        let ys = s.map { $0.y }.sorted()
        XCTAssertEqual(xs.first!, 10.5, accuracy: 1e-3)
        XCTAssertEqual(xs.last!, 49.5, accuracy: 1e-3)
        XCTAssertEqual(ys.first!, 20.5, accuracy: 1e-3)
        XCTAssertEqual(ys.last!, 39.5, accuracy: 1e-3)
    }

    func testLShapeGivesSixCorners() {
        var m = rectMask(64, 64, 10, 10, 50, 25)
        for y in 25..<50 {
            for x in 10..<25 { m[x, y] = true }
        }
        let s = MaskOps.simplifyClosed(MaskOps.traceContour(m), tolerance: 1.5)
        XCTAssertEqual(s.count, 6)
        XCTAssertGreaterThan(PolygonBuilder.area(s), 900)
    }

    func testSingleCellAndEmpty() {
        var m = BinaryMask(width: 5, height: 5)
        m[2, 2] = true
        XCTAssertEqual(MaskOps.traceContour(m), [Point2(2.5, 2.5)])
        XCTAssertTrue(MaskOps.traceContour(BinaryMask(width: 5, height: 5)).isEmpty)
    }

    func testSimplifyToRangeCapsNoisyOutline() {
        // Wavy circle: many vertices at a small tolerance; must end in 4...12.
        var pts: [Point2] = []
        for i in 0..<400 {
            let a = Double(i) * 2 * Double.pi / 400
            let r = 50 + 3 * sin(a * 23)
            pts.append(Point2(Float(100 + r * cos(a)), Float(100 + r * sin(a))))
        }
        let s = MaskOps.simplifyToRange(pts, tolerance: 1, minVertices: 4, maxVertices: 12)
        XCTAssertTrue((4...12).contains(s.count), "got \(s.count)")
    }

    func testDistanceToPolygon() {
        let square = [Point2(0, 0), Point2(1, 0), Point2(1, 1), Point2(0, 1)]
        XCTAssertEqual(MaskOps.distance(from: Point2(0.5, 0.5), to: square), 0, accuracy: 1e-6)
        XCTAssertEqual(MaskOps.distance(from: Point2(1.5, 0.5), to: square), 0.5, accuracy: 1e-6)
        XCTAssertTrue(MaskOps.contains(square, Point2(0.2, 0.9)))
        XCTAssertFalse(MaskOps.contains(square, Point2(-0.1, 0.5)))
    }

    func testExtractFullPipeline() {
        let n = 256
        var logits = [Float](repeating: -5, count: n * n)
        // Countertop-like trapezoid with a hole (object on it) and a separate blob.
        for y in 120..<200 {
            let inset = (200 - y) / 4
            for x in (30 + inset)..<(220 - inset) { logits[y * n + x] = 4 }
        }
        for y in 150..<160 {
            for x in 100..<110 { logits[y * n + x] = -3 }
        }
        for y in 20..<40 {
            for x in 20..<40 { logits[y * n + x] = 4 }
        }
        let ex = MaskOps.extract(
            logits: logits, width: n, height: n, tap: Point2(120, 180),
            thresholdLogit: 0, searchRadius: 6, tolerance: 2.5, minVertices: 4, maxVertices: 12
        )
        XCTAssertNotNil(ex)
        guard let ex else { return }
        XCTAssertTrue((4...12).contains(ex.outline.count), "verts \(ex.outline.count)")
        // Hole filled, blob excluded.
        XCTAssertTrue(ex.region[105, 155])
        XCTAssertFalse(ex.region[30, 30])
        XCTAssertEqual(ex.cellCount, ex.region.count)
        // Tap far from any region.
        XCTAssertNil(MaskOps.extract(
            logits: logits, width: n, height: n, tap: Point2(5, 250),
            thresholdLogit: 0, searchRadius: 3, tolerance: 2.5, minVertices: 4, maxVertices: 12
        ))
        // Non-finite / huge taps do not crash.
        XCTAssertNil(MaskOps.extract(
            logits: logits, width: n, height: n, tap: Point2(1e30, -1e30),
            thresholdLogit: 0, searchRadius: 3, tolerance: 2.5, minVertices: 4, maxVertices: 12
        ))
    }
}
