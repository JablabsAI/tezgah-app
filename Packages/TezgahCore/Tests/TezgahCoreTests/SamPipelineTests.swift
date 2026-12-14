import XCTest
import TezgahCore

/// Mask logits -> world corners, end to end, with a synthetic camera looking straight down.
///
/// Setup (see SamCoordsTests): image 400x300, view 300x400 portrait without crop, camera 1 m above
/// the floor (y = 0) looking down, f = 300 px. A mask cell center (mx, my) lands at
///   model (4 mx, 4 my) -> upright (4 mx * 300 / 1024, 4 my * 400 / 1024)
///   -> image (4 my * 400 / 1024, 300 - 4 mx * 300 / 1024)
///   -> world x = (image u - 200) / 300, z = (image v - 150) / 300.
final class SamPipelineTests: XCTestCase {
    private let n = SamCoords.maskSize
    private let geometry = SamFrameGeometry(
        imageWidth: 400, imageHeight: 300, viewWidth: 300, viewHeight: 400,
        displayTransform: SamCoordsTests.portraitDisplay
    )!
    private let camera = SamCoordsTests.downCamera
    /// View center = image (200, 150) = mask (128, 128) = world origin.
    private let tapImage = Point2(200, 150)
    private let tapWorld = Point3(0, 0, 0)

    private func rectLogits(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> [Float] {
        var logits = [Float](repeating: -6, count: n * n)
        for y in y0..<y1 {
            for x in x0..<x1 { logits[y * n + x] = 5 }
        }
        return logits
    }

    private func expectedWorld(_ mx: Float, _ my: Float) -> Point3 {
        let u = 4 * my * 400 / 1024
        let v = 300 - 4 * mx * 300 / 1024
        return Point3((u - 200) / 300, 0, (v - 150) / 300)
    }

    private func run(_ logits: [Float], score: Float = 0.9, planeY: Float = 0, settings: SamSettings = SamSettings()) -> SamOutcome {
        SamPipeline.evaluate(
            logits: logits, score: score, geometry: geometry, tapImage: tapImage, camera: camera,
            planeY: planeY, tapWorld: tapWorld, settings: settings
        )
    }

    func testRectangleMaskGivesFourCornersOnThePlane() {
        // 128 x 128 cells = 25 % of the mask; outline cell centers 64.5 / 191.5.
        let outcome = run(rectLogits(64, 64, 192, 192))
        XCTAssertNil(outcome.rejection)
        guard let corners = outcome.corners else { return XCTFail("no corners") }
        XCTAssertEqual(corners.count, 4)
        // (64.5, 64.5) -> (-0.330729, 0, 0.248047) etc.
        let expected = [
            expectedWorld(64.5, 64.5), expectedWorld(191.5, 64.5),
            expectedWorld(191.5, 191.5), expectedWorld(64.5, 191.5),
        ]
        XCTAssertEqual(expected[0].x, -0.330729, accuracy: 1e-5)
        XCTAssertEqual(expected[0].z, 0.248047, accuracy: 1e-5)
        for e in expected {
            let hit = corners.contains { c in
                abs(c.x - e.x) < 1e-4 && abs(c.y - e.y) < 1e-4 && abs(c.z - e.z) < 1e-4
            }
            XCTAssertTrue(hit, "missing corner \(e) in \(corners)")
        }
        // Area 0.661458 x 0.496094 = 0.328145 m².
        let local = corners.map { Point2($0.x, $0.z) }
        XCTAssertEqual(PolygonBuilder.area(local), 0.328145, accuracy: 1e-4)
        XCTAssertEqual(outcome.region?.count, 128 * 128)
    }

    func testLowScoreIsRejectedButRegionIsKept() {
        let outcome = run(rectLogits(64, 64, 192, 192), score: 0.3)
        XCTAssertEqual(outcome.rejection, .lowScore(0.3))
        XCTAssertNil(outcome.corners)
        XCTAssertNotNil(outcome.region)
    }

    func testWholeImageMaskIsRejected() {
        let outcome = run([Float](repeating: 3, count: n * n))
        XCTAssertEqual(outcome.rejection, .maskFraction(1))
    }

    func testTapOutsideTheMask() {
        let outcome = run(rectLogits(0, 0, 20, 20))
        XCTAssertEqual(outcome.rejection, .noMaskAtTap)
        XCTAssertNil(outcome.region)
    }

    func testWrongLogitCount() {
        XCTAssertEqual(run([1, 2, 3]).rejection, .noMaskAtTap)
    }

    func testTooFarFromTap() {
        var settings = SamSettings()
        settings.maxDistanceFromTap = 0.2 // corners are ~0.413 m away
        guard case .tooFar(let d)? = run(rectLogits(64, 64, 192, 192), settings: settings).rejection else {
            return XCTFail("expected tooFar")
        }
        XCTAssertEqual(d, (0.330729 * 0.330729 + 0.248047 * 0.248047).squareRoot(), accuracy: 1e-4)
    }

    func testAreaLimits() {
        var settings = SamSettings()
        settings.minAreaM2 = 1
        guard case .area(let a)? = run(rectLogits(64, 64, 192, 192), settings: settings).rejection else {
            return XCTFail("expected area")
        }
        XCTAssertEqual(a, 0.328145, accuracy: 1e-4)
    }

    func testPlaneAboveCameraMissesRays() {
        // planeY 2 with the camera at y = 1 looking down: every ray points away.
        XCTAssertEqual(run(rectLogits(64, 64, 192, 192), planeY: 2).rejection, .rayMissedPlane)
    }
}
