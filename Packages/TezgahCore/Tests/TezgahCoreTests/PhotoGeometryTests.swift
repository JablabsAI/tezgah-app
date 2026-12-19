import XCTest
import TezgahCore

/// Realistic photo (v4): homography, projection, clipping, plan, SAM mask helpers.
/// Expected values: by hand + Python mirror (D:\tezgah-app\qa-scratch\v4_expected.py, v4_dlt.py).
final class PhotoGeometryTests: XCTestCase {
    private let s: Float = 0.5.squareRoot()

    /// Camera at (0, 1.4, 0) looking 45° down toward -z; fx = fy = 1400, principal point (960, 720).
    private var downCamera: PinholeCamera {
        PinholeCamera(
            fx: 1400, fy: 1400, cx: 960, cy: 720,
            right: Point3(1, 0, 0),
            up: Point3(0, s, -s),
            back: Point3(0, s, s),
            position: Point3(0, 1.4, 0)
        )
    }

    private let square: [Point2] = [Point2(0, 0), Point2(0.6, 0), Point2(0.6, 0.6), Point2(0, 0.6)]

    // MARK: Homography

    func testDLTRecoversAKnownHomography() throws {
        // H = [[2, 0.5, 1], [0.2, 1.5, 2], [0.1, 0.05, 1]] maps the unit square to these points.
        let source = [Point2(0, 0), Point2(1, 0), Point2(1, 1), Point2(0, 1)]
        let target = [Point2(1, 2), Point2(2.727273, 2), Point2(3.043478, 3.217391), Point2(1.428571, 3.333333)]
        let h = try XCTUnwrap(Homography.estimate(from: source, to: target))
        let expected: [Double] = [2, 0.5, 1, 0.2, 1.5, 2, 0.1, 0.05, 1]
        for i in 0..<9 { XCTAssertEqual(h.m[i], expected[i], accuracy: 1e-4, "m[\(i)]") }
        // A fifth point: H(0.5, 0.25) = (2.0, 2.329412).
        let p = try XCTUnwrap(h.apply(Point2(0.5, 0.25)))
        XCTAssertEqual(p.x, 2.0, accuracy: 1e-4)
        XCTAssertEqual(p.y, 2.329412, accuracy: 1e-4)
        // Source corners come back.
        for (a, b) in zip(source, target) {
            let q = try XCTUnwrap(h.apply(a))
            XCTAssertEqual(q.x, b.x, accuracy: 1e-4)
            XCTAssertEqual(q.y, b.y, accuracy: 1e-4)
        }
    }

    func testDLTWithMorePointsIsLeastSquares() throws {
        let source = [Point2(0, 0), Point2(1, 0), Point2(1, 1), Point2(0, 1), Point2(0.5, 0.25)]
        let target = [Point2(1, 2), Point2(2.727273, 2), Point2(3.043478, 3.217391), Point2(1.428571, 3.333333), Point2(2, 2.329412)]
        let h = try XCTUnwrap(Homography.estimate(from: source, to: target))
        XCTAssertEqual(h.m[0], 2, accuracy: 1e-3)
        XCTAssertEqual(h.m[6], 0.1, accuracy: 1e-3)
    }

    func testDLTRejectsDegenerateInput() {
        // Three of the four source points on one line: no unique homography.
        let source = [Point2(0, 0), Point2(1, 0), Point2(2, 0), Point2(0, 1)]
        let target = [Point2(1, 2), Point2(2.727273, 2), Point2(4.166667, 2), Point2(1.428571, 3.333333)]
        XCTAssertNil(Homography.estimate(from: source, to: target))
        XCTAssertNil(Homography.estimate(from: Array(source.prefix(3)), to: Array(target.prefix(3))))
        XCTAssertNil(Homography([1, 2, 3]))
    }

    // MARK: Camera projection

    func testProjectIsTheInverseOfRayDirection() throws {
        // Camera at the origin looking down -z (identity axes), fx = fy = 1000, (960, 720).
        let camera = PinholeCamera(
            fx: 1000, fy: 1000, cx: 960, cy: 720,
            right: Point3(1, 0, 0), up: Point3(0, 1, 0), back: Point3(0, 0, 1), position: Point3(0, 0, 0)
        )
        // (0.1, -0.2, -2): u = 960 + 1000 * 0.1 / 2 = 1010, v = 720 - 1000 * (-0.2) / 2 = 820, depth 2.
        let projected = try XCTUnwrap(camera.project(Point3(0.1, -0.2, -2)))
        XCTAssertEqual(projected.pixel.x, 1010, accuracy: 1e-3)
        XCTAssertEqual(projected.pixel.y, 820, accuracy: 1e-3)
        XCTAssertEqual(projected.depth, 2, accuracy: 1e-6)
        let direction = camera.rayDirection(throughImagePoint: projected.pixel)
        XCTAssertEqual(direction.x / -direction.z, 0.05, accuracy: 1e-6)
        XCTAssertEqual(direction.y / -direction.z, -0.1, accuracy: 1e-6)
        // Behind the camera / closer than `near`.
        XCTAssertNil(camera.project(Point3(0, 0, 1)))
        XCTAssertNil(camera.project(Point3(0, 0, -0.005)))
        XCTAssertEqual(camera.depth(of: Point3(0, 0, 1)), -1, accuracy: 1e-6)
    }

    func testDownwardCameraProjection() throws {
        // Corner (-0.3, 0.9, -0.8): xc = -0.3, yc = 0.3·s, depth = 1.3·s ->
        // u = 960 - 1400·0.3 / 0.919239 = 503.100, v = 720 - 1400·0.212132 / 0.919239 = 396.923.
        let p = try XCTUnwrap(downCamera.project(Point3(-0.3, 0.9, -0.8)))
        XCTAssertEqual(p.pixel.x, 503.100, accuracy: 0.01)
        XCTAssertEqual(p.pixel.y, 396.923, accuracy: 0.01)
        XCTAssertEqual(p.depth, 0.919239, accuracy: 1e-5)
    }

    // MARK: Clipping

    func testClipKeepsTheFrontPart() {
        let unit = [Point2(0, 0), Point2(1, 0), Point2(1, 1), Point2(0, 1)]
        let clipped = PhotoGeometry.clip(unit) { $0.x - 0.5 }
        XCTAssertEqual(clipped, [Point2(0.5, 0), Point2(1, 0), Point2(1, 1), Point2(0.5, 1)])
        XCTAssertEqual(PolygonBuilder.area(clipped), 0.5, accuracy: 1e-6)
        XCTAssertEqual(PhotoGeometry.clip(unit) { _ in 1 }, unit)
        XCTAssertTrue(PhotoGeometry.clip(unit) { _ in -1 }.isEmpty)
    }

    // MARK: Plan

    func testPlanForACountertopInFrontOfTheCamera() throws {
        // 0.6 m square on y = 0.9, x -0.3...0.3, z -0.8...-0.2 (depth 0.919 ... 0.495 m).
        let origin = Point3(-0.3, 0.9, -0.8)
        let frame = TextureFrame.aligned(to: square)
        let plan = try PhotoGeometry.plan(
            outline: square, stoneFrame: frame, origin: origin, camera: downCamera,
            imageWidth: 1920, imageHeight: 1440, near: 0.1, padding: 0.02
        )
        XCTAssertTrue(plan.usesStoneFrame)
        XCTAssertEqual(plan.frame, frame)
        XCTAssertEqual(plan.uMin, -0.02, accuracy: 1e-6)
        XCTAssertEqual(plan.uMax, 0.62, accuracy: 1e-6)
        XCTAssertEqual(plan.vMin, -0.02, accuracy: 1e-6)
        XCTAssertEqual(plan.vMax, 0.62, accuracy: 1e-6)
        XCTAssertEqual(plan.imagePolygon.count, 4)
        let expected = [Point2(503.100, 396.923), Point2(1416.900, 396.923), Point2(1808.528, 1320.0), Point2(111.472, 1320.0)]
        for (p, e) in zip(plan.imagePolygon, expected) {
            XCTAssertEqual(p.x, e.x, accuracy: 0.05)
            XCTAssertEqual(p.y, e.y, accuracy: 0.05)
        }
        // The homography agrees with the camera: center (0.3, 0.3) -> principal point (960, 720).
        let center = try XCTUnwrap(plan.homography.apply(Point2(0.3, 0.3)))
        XCTAssertEqual(center.x, 960, accuracy: 0.05)
        XCTAssertEqual(center.y, 720, accuracy: 0.05)
        let corner = try XCTUnwrap(plan.homography.apply(Point2(0.6, 0.6)))
        XCTAssertEqual(corner.x, 1808.528, accuracy: 0.05)
        XCTAssertEqual(corner.y, 1320.0, accuracy: 0.05)
        // Nearest corner depth 0.494975 -> 1400 / 0.494975 = 2828.43 px/m.
        XCTAssertEqual(plan.maxPixelsPerMeter, 2828.43, accuracy: 0.5)
        let inner = try XCTUnwrap(plan.interiorPixel)
        XCTAssertTrue(MaskOps.contains(plan.imagePolygon, inner))
    }

    func testPlanFallsBackToACameraAlignedFrame() throws {
        // L-shape laid along a 45° axis: its bounding box in the stone frame reaches z = 1.33 (behind
        // the camera, depth < 0), while the L itself stays at z <= 0.338 (depth >= 0.115).
        let diagonal = TextureFrame(origin: Point2(0, 0), axisU: Point2(1, 1))
        let lInFrame: [Point2] = [
            Point2(0, 0), Point2(2, 0), Point2(2, 0.6), Point2(0.6, 0.6), Point2(0.6, 2), Point2(0, 2),
        ]
        let outline = lInFrame.map { diagonal.point(u: $0.x, v: $0.y) }
        let stoneFrame = TextureFrame.aligned(to: outline)
        XCTAssertEqual(stoneFrame.axisU.x, s, accuracy: 1e-5)
        XCTAssertEqual(stoneFrame.axisU.y, s, accuracy: 1e-5)
        let plan = try PhotoGeometry.plan(
            outline: outline, stoneFrame: stoneFrame, origin: Point3(0, 0.9, -1.5), camera: downCamera,
            imageWidth: 1920, imageHeight: 1440, near: 0.1, padding: 0.02
        )
        XCTAssertFalse(plan.usesStoneFrame)
        // v follows the horizontal viewing direction (-z): axisU = (-1, 0), axisV = (0, -1).
        XCTAssertEqual(plan.frame.axisU.x, -1, accuracy: 1e-5)
        XCTAssertEqual(plan.frame.axisV.y, -1, accuracy: 1e-5)
        XCTAssertEqual(plan.rectCorners.count, 4)
        XCTAssertEqual(plan.imagePolygon.count, 6)
    }

    func testPlanBehindTheCameraThrows() {
        // Countertop at z = +1 ... +1.6: behind a camera that looks toward -z.
        XCTAssertThrowsError(try PhotoGeometry.plan(
            outline: square, stoneFrame: TextureFrame.aligned(to: square), origin: Point3(-0.3, 0.9, 1.0),
            camera: downCamera, imageWidth: 1920, imageHeight: 1440
        )) { error in
            XCTAssertEqual(error as? PhotoPlanError, .behindCamera)
        }
    }

    func testPlanOutOfViewThrows() {
        // Far to the right: x 5...5.6 at depth ~0.7 -> u > 10000 px.
        XCTAssertThrowsError(try PhotoGeometry.plan(
            outline: square, stoneFrame: TextureFrame.aligned(to: square), origin: Point3(5, 0.9, -0.8),
            camera: downCamera, imageWidth: 1920, imageHeight: 1440
        )) { error in
            XCTAssertEqual(error as? PhotoPlanError, .outOfView)
        }
    }

    // MARK: Texture resolution / masks

    func testTexturePixelsPerMeter() {
        // Native 1012 px / 0.6 m = 1686.7 px/m.
        XCTAssertEqual(PhotoGeometry.texturePixelsPerMeter(native: 1686.7, imagePixelsPerMeter: 400), 600, accuracy: 1e-3)
        XCTAssertEqual(PhotoGeometry.texturePixelsPerMeter(native: 1686.7, imagePixelsPerMeter: 2828), 1686.7, accuracy: 1e-3)
        XCTAssertEqual(PhotoGeometry.texturePixelsPerMeter(native: 1686.7, imagePixelsPerMeter: 10), 128, accuracy: 1e-3)
    }

    func testCoverageOfAMaskInsideAPolygon() throws {
        // 4 x 4 mask, polygon x 0...2 (8 cell centers inside), region = column 0 (4 cells) -> 0.5.
        var region = BinaryMask(width: 4, height: 4)
        for y in 0..<4 { region.cells[y * 4] = true }
        let polygon = [Point2(0, 0), Point2(2, 0), Point2(2, 4), Point2(0, 4)]
        XCTAssertEqual(try XCTUnwrap(PhotoGeometry.coverage(of: region, inside: polygon)), 0.5, accuracy: 1e-6)
        // Polygon outside the mask: no cell inside.
        XCTAssertNil(PhotoGeometry.coverage(of: region, inside: [Point2(10, 10), Point2(12, 10), Point2(12, 12)]))
        // Huge projected coordinates do not trap.
        XCTAssertNotNil(PhotoGeometry.coverage(of: region, inside: [Point2(-1e9, -1e9), Point2(1e9, -1e9), Point2(0, 1e9)]))
    }

    func testObjectAwareRegionKeepsHoles() throws {
        // 5 x 5 logits: a ring of positive cells around a negative center (a cup on the counter).
        var logits = [Float](repeating: -1, count: 25)
        for y in 1...3 {
            for x in 1...3 where !(x == 2 && y == 2) { logits[y * 5 + x] = 1 }
        }
        let region = try XCTUnwrap(PhotoGeometry.objectAwareRegion(
            logits: logits, width: 5, height: 5, prompt: Point2(1.5, 1.5), threshold: 0, searchRadius: 2
        ))
        XCTAssertEqual(region.count, 8)
        XCTAssertFalse(region[2, 2], "the object stays a hole")
        // The corner-finding pipeline fills it (9 cells).
        let filled = MaskOps.fillHoles(region)
        XCTAssertEqual(filled.count, 9)
    }

    // MARK: Texture frame

    func testBoundingFrame() {
        let frame = TextureFrame.bounding(square, axisU: Point2(0, 1))
        // u along +y, v = (-1, 0): v of x = 0.6 is -0.6 -> origin x = 0.6.
        XCTAssertEqual(frame.origin.x, 0.6, accuracy: 1e-6)
        XCTAssertEqual(frame.origin.y, 0, accuracy: 1e-6)
        let c = frame.coordinates(of: Point2(0, 0.6))
        XCTAssertEqual(c.x, 0.6, accuracy: 1e-6)
        XCTAssertEqual(c.y, 0.6, accuracy: 1e-6)
    }
}
