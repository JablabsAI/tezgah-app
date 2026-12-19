import XCTest
import TezgahCore

final class PolygonBuilderTests: XCTestCase {
    // 1.2 m x 1.2 m, counter-clockwise in (x, z).
    let square: [Point2] = [Point2(0, 0), Point2(1.2, 0), Point2(1.2, 1.2), Point2(0, 1.2)]
    // L: 2 x 2 with a 1.4 x 1.4 notch. Area = 2*0.6 + 0.6*1.4 = 2.04 m².
    let lShape: [Point2] = [
        Point2(0, 0), Point2(2, 0), Point2(2, 0.6), Point2(0.6, 0.6), Point2(0.6, 2), Point2(0, 2),
    ]
    // U: 3 x 2 minus 1.8 x 1.4 inner notch. Area = 6 - 2.52 = 3.48 m².
    let uShape: [Point2] = [
        Point2(0, 0), Point2(3, 0), Point2(3, 2), Point2(2.4, 2),
        Point2(2.4, 0.6), Point2(0.6, 0.6), Point2(0.6, 2), Point2(0, 2),
    ]

    // MARK: Helpers

    private func cross(_ a: Point3, _ b: Point3) -> Point3 {
        Point3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }

    private func dot(_ a: Point3, _ b: Point3) -> Float {
        a.x * b.x + a.y * b.y + a.z * b.z
    }

    /// Every triangle's right-hand face normal must agree with its vertex normals.
    private func assertFacesMatchNormals(_ mesh: MeshData, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(mesh.indices.count % 3, 0, file: file, line: line)
        var t = 0
        while t + 2 < mesh.indices.count {
            let ia = Int(mesh.indices[t]), ib = Int(mesh.indices[t + 1]), ic = Int(mesh.indices[t + 2])
            let n = cross(mesh.positions[ib] - mesh.positions[ia], mesh.positions[ic] - mesh.positions[ia])
            XCTAssertGreaterThan(dot(n, mesh.normals[ia]), 0, "triangle \(t / 3) faces the wrong way", file: file, line: line)
            t += 3
        }
    }

    private func assertAllTrianglesCCW(_ points: [Point2], _ tris: [UInt32], file: StaticString = #filePath, line: UInt = #line) {
        var t = 0
        while t + 2 < tris.count {
            let a = PolygonBuilder.triangulatedArea(points, [tris[t], tris[t + 1], tris[t + 2]])
            XCTAssertGreaterThan(a, 0, "triangle \(t / 3) is not CCW", file: file, line: line)
            t += 3
        }
    }

    // MARK: Area / winding

    func testSquareAreaAndWinding() {
        XCTAssertEqual(PolygonBuilder.signedArea(square), 1.44, accuracy: 1e-5)
        XCTAssertEqual(PolygonBuilder.winding(square), .counterClockwise)
        XCTAssertEqual(PolygonBuilder.winding(Array(square.reversed())), .clockwise)
        XCTAssertEqual(PolygonBuilder.signedArea(Array(square.reversed())), -1.44, accuracy: 1e-5)
    }

    // MARK: Triangulation

    func testSquareTriangulation() {
        let tris = PolygonBuilder.triangulate(square)
        XCTAssertEqual(tris.count, 6)
        XCTAssertEqual(PolygonBuilder.triangulatedArea(square, tris), 1.44, accuracy: 1e-5)
        assertAllTrianglesCCW(square, tris)
    }

    func testLShapeTriangulation() {
        let tris = PolygonBuilder.triangulate(lShape)
        XCTAssertEqual(tris.count, (6 - 2) * 3)
        XCTAssertEqual(PolygonBuilder.area(lShape), 2.04, accuracy: 1e-5)
        XCTAssertEqual(PolygonBuilder.triangulatedArea(lShape, tris), 2.04, accuracy: 1e-5)
        assertAllTrianglesCCW(lShape, tris)
    }

    func testUShapeTriangulation() {
        let tris = PolygonBuilder.triangulate(uShape)
        XCTAssertEqual(tris.count, (8 - 2) * 3)
        XCTAssertEqual(PolygonBuilder.area(uShape), 3.48, accuracy: 1e-5)
        XCTAssertEqual(PolygonBuilder.triangulatedArea(uShape, tris), 3.48, accuracy: 1e-5)
        assertAllTrianglesCCW(uShape, tris)
    }

    func testReversedWindingTriangulation() {
        for shape in [square, lShape, uShape] {
            let reversed = Array(shape.reversed())
            let tris = PolygonBuilder.triangulate(reversed)
            XCTAssertEqual(tris.count, (shape.count - 2) * 3)
            XCTAssertEqual(PolygonBuilder.triangulatedArea(reversed, tris), PolygonBuilder.area(shape), accuracy: 1e-5)
            assertAllTrianglesCCW(reversed, tris)
        }
    }

    // MARK: Cleaning

    func testCollinearPointsAreRemoved() {
        let pts = [Point2(0, 0), Point2(0.6, 0), Point2(1.2, 0), Point2(1.2, 0.6), Point2(1.2, 1.2), Point2(0, 1.2)]
        XCTAssertEqual(PolygonBuilder.clean(pts), square)
    }

    func testNearlyCollinearPointWithinToleranceIsRemoved() {
        // 2 mm off the edge; tolerance is 3 mm.
        let pts = [Point2(0, 0), Point2(0.6, 0.002), Point2(1.2, 0), Point2(1.2, 1.2), Point2(0, 1.2)]
        XCTAssertEqual(PolygonBuilder.clean(pts).count, 4)
    }

    func testRealCornerIsKept() {
        // 5 cm step is a real corner.
        let pts = [Point2(0, 0), Point2(0.6, 0.05), Point2(1.2, 0), Point2(1.2, 1.2), Point2(0, 1.2)]
        XCTAssertEqual(PolygonBuilder.clean(pts).count, 5)
    }

    func testDuplicatePointsAreRemoved() {
        let pts = [Point2(0, 0), Point2(0, 0.001), Point2(1, 0), Point2(1, 1), Point2(0, 1), Point2(0.002, 0)]
        XCTAssertEqual(PolygonBuilder.clean(pts), [Point2(0, 0), Point2(1, 0), Point2(1, 1), Point2(0, 1)])
    }

    // MARK: Validation

    func testSelfIntersection() {
        // Edges (0,0)-(2,2) and (2,0)-(0,1) cross at (2/3, 2/3). Area = 1 (not degenerate).
        let bowtie = [Point2(0, 0), Point2(2, 2), Point2(2, 0), Point2(0, 1)]
        XCTAssertTrue(PolygonBuilder.isSelfIntersecting(bowtie))
        XCTAssertThrowsError(try PolygonBuilder.validated(bowtie)) { error in
            XCTAssertEqual(error as? PolygonError, .selfIntersecting)
        }
        XCTAssertFalse(PolygonBuilder.isSelfIntersecting(square))
        XCTAssertFalse(PolygonBuilder.isSelfIntersecting(lShape))
        XCTAssertFalse(PolygonBuilder.isSelfIntersecting(uShape))
    }

    func testSymmetricBowTieReportsCrossingNotDegenerate() {
        // QA-8: lobes of (0,0)-(1,1)-(1,0)-(0,1) cancel: signed area 0 (shoelace 0 - 1 + 1 + 0 = 0),
        // but the fan triangles have |−1| / 2 + |1| / 2 = 1 m² and edges (0,0)-(1,1) / (1,0)-(0,1) cross.
        let bowtie = [Point2(0, 0), Point2(1, 1), Point2(1, 0), Point2(0, 1)]
        XCTAssertEqual(PolygonBuilder.area(bowtie), 0, accuracy: 1e-9)
        XCTAssertThrowsError(try PolygonBuilder.validated(bowtie)) { error in
            XCTAssertEqual(error as? PolygonError, .selfIntersecting)
        }
        // Same through the full build used by "Bitti".
        XCTAssertThrowsError(try PolygonBuilder.buildCounter(points: bowtie, viewer: nil)) { error in
            XCTAssertEqual(error as? PolygonError, .selfIntersecting)
        }
    }

    func testTooFewPoints() {
        XCTAssertThrowsError(try PolygonBuilder.validated([Point2(0, 0), Point2(1, 0)])) { error in
            XCTAssertEqual(error as? PolygonError, .tooFewPoints)
        }
        XCTAssertThrowsError(try PolygonBuilder.validated([])) { error in
            XCTAssertEqual(error as? PolygonError, .tooFewPoints)
        }
        // Three taps on the same spot collapse to one point.
        XCTAssertThrowsError(try PolygonBuilder.validated([Point2(0, 0), Point2(0.001, 0), Point2(0, 0.001)])) { error in
            XCTAssertEqual(error as? PolygonError, .tooFewPoints)
        }
        XCTAssertThrowsError(try PolygonBuilder.buildCounter(points: [Point2(0, 0), Point2(1, 0)], viewer: nil))
    }

    func testCollinearOutlineIsDegenerate() {
        XCTAssertThrowsError(try PolygonBuilder.validated([Point2(0, 0), Point2(1, 0), Point2(2, 0)])) { error in
            XCTAssertEqual(error as? PolygonError, .degenerate)
        }
        XCTAssertThrowsError(try PolygonBuilder.validated([Point2(0, 0), Point2(1, 0), Point2(2, 0), Point2(3, 0)])) { error in
            XCTAssertEqual(error as? PolygonError, .degenerate)
        }
    }

    // MARK: Projection

    func testProjectionToHorizontalPlane() {
        let world = [Point3(1, 0.90, 2), Point3(2, 0.95, 3), Point3(0.5, 0.88, 2)]
        let local = PolygonBuilder.projectToHorizontalPlane(world, origin: world[0])
        XCTAssertEqual(local, [Point2(0, 0), Point2(1, 1), Point2(-0.5, 0)])
    }

    // MARK: Mesh

    func testUVScaleSixtyCentimeterTexture() throws {
        // 60 cm texture -> a 1.2 m edge spans 2.0 UV units.
        let geometry = try PolygonBuilder.buildCounter(
            points: square, viewer: nil, options: CounterGeometryOptions(textureSizeMeters: 0.6)
        )
        let top = geometry.top
        XCTAssertEqual(top.vertexCount, 4)
        XCTAssertEqual(top.triangleCount, 2)
        guard let i = top.positions.firstIndex(where: { abs($0.x - 1.2) < 1e-6 && abs($0.z) < 1e-6 }) else {
            return XCTFail("corner (1.2, 0) missing")
        }
        XCTAssertEqual(top.uvs[i].x, 2.0, accuracy: 1e-5)
        XCTAssertEqual(top.uvs[i].y, 0.0, accuracy: 1e-5)
        guard let j = top.positions.firstIndex(where: { abs($0.x - 1.2) < 1e-6 && abs($0.z - 1.2) < 1e-6 }) else {
            return XCTFail("corner (1.2, 1.2) missing")
        }
        XCTAssertEqual(top.uvs[j].x, 2.0, accuracy: 1e-5)
        XCTAssertEqual(top.uvs[j].y, 2.0, accuracy: 1e-5)
        for p in top.positions { XCTAssertEqual(p.y, 0.002, accuracy: 1e-7) }
        for n in top.normals { XCTAssertEqual(n, Point3(0, 1, 0)) }
        XCTAssertTrue(geometry.band.isEmpty, "no viewer -> no front band")
    }

    func testFrontEdgeSelection() {
        // Viewer in front of the z = 1.2 edge (edge 2 of the CCW square).
        let viewer = Point2(0.6, 5)
        XCTAssertEqual(PolygonBuilder.frontEdges(square, viewer: viewer, minCos: 0.35), [false, false, true, false])
        // Same square drawn clockwise: the z = 1.2 edge is now edge 0.
        let cw = [Point2(0, 1.2), Point2(1.2, 1.2), Point2(1.2, 0), Point2(0, 0)]
        XCTAssertEqual(PolygonBuilder.frontEdges(cw, viewer: viewer, minCos: 0.35), [true, false, false, false])
    }

    func testFrontEdgeFallbackPicksOneEdge() {
        // Viewer inside the polygon: no edge faces it; exactly one edge is still chosen.
        let front = PolygonBuilder.frontEdges(square, viewer: Point2(0.6, 0.6), minCos: 0.35)
        XCTAssertEqual(front.filter { $0 }.count, 1)
    }

    func testOutwardNormalsForBothWindings() {
        let ccw = PolygonBuilder.outwardNormals(square)
        XCTAssertEqual(ccw[0].x, 0, accuracy: 1e-6)
        XCTAssertEqual(ccw[0].y, -1, accuracy: 1e-6)
        XCTAssertEqual(ccw[1].x, 1, accuracy: 1e-6)
        let cw = PolygonBuilder.outwardNormals([Point2(0, 1.2), Point2(1.2, 1.2), Point2(1.2, 0), Point2(0, 0)])
        XCTAssertEqual(cw[0].x, 0, accuracy: 1e-6)
        XCTAssertEqual(cw[0].y, 1, accuracy: 1e-6)
    }

    func testFrontBandGeometryAndUVContinuity() throws {
        let options = CounterGeometryOptions(textureSizeMeters: 0.6, topOffset: 0.002, bandHeight: 0.02, frontEdgeMinCos: 0.35)
        let geometry = try PolygonBuilder.buildCounter(points: square, viewer: Point2(0.6, 5), options: options)
        XCTAssertEqual(geometry.frontEdges, [false, false, true, false])
        let band = geometry.band
        XCTAssertEqual(band.vertexCount, 4)
        XCTAssertEqual(band.triangleCount, 2)
        for n in band.normals {
            XCTAssertEqual(n.x, 0, accuracy: 1e-6)
            XCTAssertEqual(n.y, 0, accuracy: 1e-6)
            XCTAssertEqual(n.z, 1, accuracy: 1e-6)
        }
        for (k, p) in band.positions.enumerated() {
            XCTAssertEqual(p.z, 1.2, accuracy: 1e-6)
            if abs(p.y - 0.002) < 1e-6 {
                // Top edge of the band: same UV as the top face at that corner.
                guard let i = geometry.top.positions.firstIndex(where: { abs($0.x - p.x) < 1e-6 && abs($0.z - p.z) < 1e-6 }) else {
                    return XCTFail("band corner not on top face")
                }
                XCTAssertEqual(band.uvs[k].x, geometry.top.uvs[i].x, accuracy: 1e-6)
                XCTAssertEqual(band.uvs[k].y, geometry.top.uvs[i].y, accuracy: 1e-6)
            } else {
                // Bottom edge: 2 cm lower, UV continues outward (+z) by 0.02 / 0.6.
                XCTAssertEqual(p.y, -0.018, accuracy: 1e-6)
                XCTAssertEqual(band.uvs[k].x, p.x / 0.6, accuracy: 1e-5)
                XCTAssertEqual(band.uvs[k].y, (1.2 + 0.02) / 0.6, accuracy: 1e-5)
            }
        }
    }

    func testAllFacesPointAlongTheirNormals() throws {
        let viewer = Point2(1, 6)
        for shape in [square, lShape, uShape, Array(square.reversed()), Array(lShape.reversed()), Array(uShape.reversed())] {
            let geometry = try PolygonBuilder.buildCounter(points: shape, viewer: viewer)
            XCTAssertFalse(geometry.band.isEmpty)
            assertFacesMatchNormals(geometry.combined)
            XCTAssertEqual(geometry.combined.vertexCount, geometry.top.vertexCount + geometry.band.vertexCount)
            XCTAssertEqual(geometry.combined.indices.count, geometry.top.indices.count + geometry.band.indices.count)
            XCTAssertEqual(geometry.combined.uvs.count, geometry.combined.vertexCount)
            XCTAssertEqual(geometry.combined.normals.count, geometry.combined.vertexCount)
        }
    }

    func testOutlineKeepsDrawingOrderAfterCleaning() throws {
        let cw = Array(square.reversed())
        let geometry = try PolygonBuilder.buildCounter(points: cw, viewer: nil)
        XCTAssertEqual(geometry.outline, cw)
    }
    // MARK: v4 (device test 2026-12-19): planar top, texture frame along the longest edge

    func testPlaneHeightIsTheMedian() {
        XCTAssertEqual(PolygonBuilder.planeHeight([0.91, 0.90, 0.95]), 0.91)
        XCTAssertEqual(PolygonBuilder.planeHeight([0.90, 0.92, 0.94, 1.10])!, 0.93, accuracy: 1e-6)
        XCTAssertEqual(PolygonBuilder.planeHeight([0.9]), 0.9)
        XCTAssertNil(PolygonBuilder.planeHeight([]))
    }

    func testTopFaceIsOnePlaneFacingUp() throws {
        for shape in [square, lShape, uShape, Array(lShape.reversed()), Array(uShape.reversed())] {
            let geometry = try PolygonBuilder.buildCounter(points: shape, viewer: nil)
            let top = geometry.top
            for p in top.positions { XCTAssertEqual(p.y, 0.002, accuracy: 1e-7) }
            for n in top.normals { XCTAssertEqual(n, Point3(0, 1, 0)) }
            // Counter-clockwise seen from +y: (b - a) x (c - a) points up for every triangle.
            var t = 0
            while t + 2 < top.indices.count {
                let a = top.positions[Int(top.indices[t])]
                let b = top.positions[Int(top.indices[t + 1])]
                let c = top.positions[Int(top.indices[t + 2])]
                XCTAssertGreaterThan(cross(b - a, c - a).y, 0, "triangle \(t / 3) faces down")
                t += 3
            }
            XCTAssertEqual(PolygonBuilder.triangulatedArea(geometry.outline, PolygonBuilder.triangulate(geometry.outline)),
                           PolygonBuilder.area(shape), accuracy: 1e-5)
        }
    }

    func testTextureFrameFollowsTheLongestEdge() throws {
        // 0.6 m deep counter (front edge 2.0 m, back edge 1.9 m) rotated by 30°: u runs along the 2 m
        // edge, so the seams are parallel to the stone's edges and the depth (= one 60 cm tile) has no
        // seam: v in 0...1.
        let c: Float = 0.8660254, sn: Float = 0.5
        func rotate(_ u: Float, _ v: Float) -> Point2 { Point2(u * c - v * sn, u * sn + v * c) }
        let rotated: [Point2] = [rotate(0, 0), rotate(2, 0), rotate(1.95, 0.6), rotate(0.05, 0.6)]
        let geometry = try PolygonBuilder.buildCounter(
            points: rotated, viewer: nil, options: CounterGeometryOptions(textureSizeMeters: 0.6)
        )
        let frame = geometry.textureFrame
        XCTAssertEqual(frame.axisU.x, c, accuracy: 1e-5)
        XCTAssertEqual(frame.axisU.y, sn, accuracy: 1e-5)
        XCTAssertEqual(frame.axisV.x, -sn, accuracy: 1e-5)
        XCTAssertEqual(frame.axisV.y, c, accuracy: 1e-5)
        let expected: [Point2] = [Point2(0, 0), Point2(2 / 0.6, 0), Point2(1.95 / 0.6, 1), Point2(0.05 / 0.6, 1)]
        for (uv, e) in zip(geometry.top.uvs, expected) {
            XCTAssertEqual(uv.x, e.x, accuracy: 1e-4)
            XCTAssertEqual(uv.y, e.y, accuracy: 1e-4)
        }
        XCTAssertEqual(frame.extent(of: geometry.outline).x, 2, accuracy: 1e-5)
        XCTAssertEqual(frame.extent(of: geometry.outline).y, 0.6, accuracy: 1e-5)
    }

    func testTextureFrameOriginIsTheBoundingBoxCorner() {
        // Square drawn from (1.2, 1.2): every UV is still >= 0.
        let frame = TextureFrame.aligned(to: [Point2(1.2, 1.2), Point2(0, 1.2), Point2(0, 0), Point2(1.2, 0)])
        for p in square {
            let uv = frame.uv(of: p, tileMeters: 0.6)
            XCTAssertGreaterThanOrEqual(uv.x, -1e-6)
            XCTAssertGreaterThanOrEqual(uv.y, -1e-6)
            XCTAssertLessThanOrEqual(uv.x, 2 + 1e-5)
            XCTAssertLessThanOrEqual(uv.y, 2 + 1e-5)
        }
        XCTAssertEqual(TextureFrame.aligned(to: [Point2(1, 1)]), TextureFrame.identity)
    }

    func testNoBandWhenTheBandIsOff() throws {
        // AppConfig.frontBandEnabled = false passes bandHeight 0 (v4): no band even with a viewer.
        let geometry = try PolygonBuilder.buildCounter(
            points: square, viewer: Point2(0.6, 5), options: CounterGeometryOptions(bandHeight: 0)
        )
        XCTAssertTrue(geometry.band.isEmpty)
        XCTAssertEqual(geometry.frontEdges, [false, false, false, false])
        XCTAssertEqual(geometry.combined, geometry.top)
    }
}
