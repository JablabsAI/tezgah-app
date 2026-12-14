import XCTest
import TezgahCore

/// Coordinate spaces (view <-> image <-> 1024 model <-> 256 mask), camera rays, half floats.
/// Expected values computed by hand (see comments).
final class SamCoordsTests: XCTestCase {
    private func assertNear(_ a: Point2, _ b: Point2, _ tol: Float = 1e-3, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.x, b.x, accuracy: tol, file: file, line: line)
        XCTAssertEqual(a.y, b.y, accuracy: tol, file: file, line: line)
    }

    private func assertNear(_ a: Point3, _ b: Point3, _ tol: Float = 1e-4, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.x, b.x, accuracy: tol, file: file, line: line)
        XCTAssertEqual(a.y, b.y, accuracy: tol, file: file, line: line)
        XCTAssertEqual(a.z, b.z, accuracy: tol, file: file, line: line)
    }

    /// Portrait back camera without crop: normalized image (xn, yn) -> normalized view (1 - yn, xn).
    static let portraitDisplay = Affine2D(a: 0, b: 1, c: -1, d: 0, tx: 1, ty: 0)

    // MARK: Affine2D

    func testAffineThenMatchesSequentialApply() {
        let t1 = Affine2D(a: 2, b: 0.5, c: -1, d: 3, tx: 4, ty: -2)
        let t2 = Affine2D(a: 0, b: 1, c: -1, d: 0, tx: 10, ty: 5)
        let p = Point2(1.5, -2)
        assertNear(t1.then(t2).apply(p), t2.apply(t1.apply(p)))
    }

    func testAffineInverse() {
        let t = Affine2D(a: 2, b: 0.5, c: -1, d: 3, tx: 4, ty: -2)
        let inv = t.inverted()!
        let p = Point2(7, -3)
        assertNear(inv.apply(t.apply(p)), p)
        assertNear(t.then(inv).apply(p), p)
        XCTAssertNil(Affine2D(a: 1, b: 2, c: 2, d: 4, tx: 0, ty: 0).inverted())
    }

    // MARK: Rotation

    func testQuarterTurnsFromImageAxis() {
        XCTAssertEqual(SamCoords.quarterTurns(imageXAxisInView: 1, 0), 0)
        XCTAssertEqual(SamCoords.quarterTurns(imageXAxisInView: 0, 2), 1) // image +x points down the screen
        XCTAssertEqual(SamCoords.quarterTurns(imageXAxisInView: -1, 0.1), 2)
        XCTAssertEqual(SamCoords.quarterTurns(imageXAxisInView: 0.05, -1), 3)
    }

    func testRotationRoundTripAllTurns() {
        let w: Float = 640
        let h: Float = 480
        for k in 0..<4 {
            let to = SamCoords.imageToUpright(width: w, height: h, turns: k)
            let from = SamCoords.uprightToImage(width: w, height: h, turns: k)
            let size = SamCoords.rotatedSize(width: 640, height: 480, turns: k)
            for p in [Point2(0, 0), Point2(10, 20), Point2(639, 479), Point2(320.5, 1.25)] {
                let u = to.apply(p)
                assertNear(from.apply(u), p)
                XCTAssertTrue(u.x >= 0 && u.x <= Float(size.width) && u.y >= 0 && u.y <= Float(size.height))
            }
        }
    }

    func testQuarterTurnClockwiseMovesTopLeftToTopRight() {
        // Landscape 640x480 sensor image shown in portrait: rotate 90 deg CW, top-left -> top-right.
        assertNear(SamCoords.imageToUpright(width: 640, height: 480, turns: 1).apply(Point2(0, 0)), Point2(480, 0))
        // Image +x (right) becomes down: (640, 0) -> (480, 640).
        assertNear(SamCoords.imageToUpright(width: 640, height: 480, turns: 1).apply(Point2(640, 0)), Point2(480, 640))
    }

    // MARK: Frame geometry

    func testPortraitGeometryWithoutCrop() {
        // Image 400x300 (sensor landscape), view 300x400 (portrait), no crop.
        let g = SamFrameGeometry(
            imageWidth: 400, imageHeight: 300, viewWidth: 300, viewHeight: 400,
            displayTransform: Self.portraitDisplay
        )!
        XCTAssertEqual(g.turns, 1)
        XCTAssertEqual(g.uprightWidth, 300)
        XCTAssertEqual(g.uprightHeight, 400)
        // View center -> image center -> model center -> mask center.
        let img = g.viewToImage.apply(Point2(150, 200))
        assertNear(img, Point2(200, 150))
        assertNear(g.imageToModel.apply(img), Point2(512, 512))
        assertNear(g.imageToMask(img), Point2(128, 128))
        // View top-left = upright top-left = image bottom-left (0, 300) = model (0, 0).
        assertNear(g.viewToImage.apply(Point2(0, 0)), Point2(0, 300))
        assertNear(g.imageToModel.apply(Point2(0, 300)), Point2(0, 0))
        // Stretch: image (400, 300) = upright (0, 400) = model (0, 1024).
        assertNear(g.imageToModel.apply(Point2(400, 300)), Point2(0, 1024))
        // Mask corners map onto the view corners.
        assertNear(g.maskToView.apply(Point2(0, 0)), Point2(0, 0))
        assertNear(g.maskToView.apply(Point2(256, 256)), Point2(300, 400))
        assertNear(g.maskToView.apply(Point2(256, 0)), Point2(300, 0))
        // Round trips.
        let p = Point2(123.4, 56.7)
        assertNear(g.modelToImage.apply(g.imageToModel.apply(p)), p)
        assertNear(g.maskToImage(g.imageToMask(p)), p)
        assertNear(g.viewToImage.apply(g.imageToView.apply(p)), p)
    }

    func testPortraitGeometryWithAspectFillCrop() {
        // iPhone-like: image 1920x1440, view 390x844. Upright 1440x1920 is scaled by 844/1920 to
        // 633 x 844 and cropped to 390 wide (121.5 pt cut on each side):
        // x' = (633 * (1 - yn) - 121.5) / 390 = -1.623077 * yn + 1.311538, y' = xn.
        let scale: Float = 844.0 / 1920.0
        let shown: Float = 1440 * scale // 633
        let cut: Float = (shown - 390) / 2
        let display = Affine2D(a: 0, b: 1, c: -shown / 390, d: 0, tx: (shown - cut) / 390, ty: 0)
        let g = SamFrameGeometry(
            imageWidth: 1920, imageHeight: 1440, viewWidth: 390, viewHeight: 844, displayTransform: display
        )!
        XCTAssertEqual(g.turns, 1)
        assertNear(g.viewToImage.apply(Point2(195, 422)), Point2(960, 720), 1e-2)
        assertNear(g.maskToView.apply(Point2(128, 128)), Point2(195, 422), 1e-2)
        // The left view edge is 121.5 pt into the upright image: upright x = 121.5 / scale = 276.4 px
        // -> image y = 1440 - 276.4 = 1163.6.
        assertNear(g.viewToImage.apply(Point2(0, 0)), Point2(0, 1440 - cut / scale), 1e-1)
    }

    func testInvalidGeometry() {
        XCTAssertNil(SamFrameGeometry(imageWidth: 0, imageHeight: 300, viewWidth: 300, viewHeight: 400,
                                      displayTransform: Self.portraitDisplay))
        XCTAssertNil(SamFrameGeometry(imageWidth: 400, imageHeight: 300, viewWidth: 300, viewHeight: 400,
                                      displayTransform: Affine2D(a: 0, b: 0, c: 0, d: 0, tx: 0, ty: 0)))
    }

    // MARK: Camera ray

    /// Camera 1 m above the floor looking straight down; image 400x300, f = 300 px, principal point at the center.
    /// Camera axes: right = +x, back = +y (it looks down -y), up = back x right = (0, 0, -1).
    static let downCamera = PinholeCamera(
        fx: 300, fy: 300, cx: 200, cy: 150,
        right: Point3(1, 0, 0), up: Point3(0, 0, -1), back: Point3(0, 1, 0), position: Point3(0, 1, 0)
    )

    func testRayThroughImageMeetsFloor() {
        // Ray direction ((u - 200) / 300, -1, (v - 150) / 300); at y = 0: t = 1.
        assertNear(Self.downCamera.intersectHorizontalPlane(imagePoint: Point2(200, 150), planeY: 0)!, Point3(0, 0, 0))
        assertNear(Self.downCamera.intersectHorizontalPlane(imagePoint: Point2(500, 150), planeY: 0)!, Point3(1, 0, 0))
        assertNear(Self.downCamera.intersectHorizontalPlane(imagePoint: Point2(200, 0), planeY: 0)!, Point3(0, 0, -0.5))
        // Plane 0.1 m below the camera: t = 0.1.
        assertNear(Self.downCamera.intersectHorizontalPlane(imagePoint: Point2(500, 150), planeY: 0.9)!, Point3(0.1, 0.9, 0))
        // Plane above the camera: behind.
        XCTAssertNil(Self.downCamera.intersectHorizontalPlane(imagePoint: Point2(200, 150), planeY: 2))
    }

    func testHorizontalRayIsParallel() {
        // Camera looking along -z (identity pose), 1 m above the floor: the center ray never hits.
        let cam = PinholeCamera(
            fx: 300, fy: 300, cx: 200, cy: 150,
            right: Point3(1, 0, 0), up: Point3(0, 1, 0), back: Point3(0, 0, 1), position: Point3(0, 1, 0)
        )
        XCTAssertNil(cam.intersectHorizontalPlane(imagePoint: Point2(200, 150), planeY: 0))
        // Bottom edge (v = 300): direction (0, -0.5, -1) -> hits at z = -2.
        assertNear(cam.intersectHorizontalPlane(imagePoint: Point2(200, 300), planeY: 0)!, Point3(0, 0, -2))
        // Top edge looks up: plane is behind.
        XCTAssertNil(cam.intersectHorizontalPlane(imagePoint: Point2(200, 0), planeY: 0))
    }

    // MARK: Half float

    func testHalfFloat() {
        XCTAssertEqual(HalfFloat.toFloat(0x3C00), 1)
        XCTAssertEqual(HalfFloat.toFloat(0xC000), -2)
        XCTAssertEqual(HalfFloat.toFloat(0x7BFF), 65504)
        XCTAssertEqual(HalfFloat.toFloat(0x0400), 6.1035156e-05, accuracy: 1e-12) // smallest normal
        XCTAssertEqual(HalfFloat.toFloat(0x0001), 5.9604645e-08, accuracy: 1e-14) // smallest subnormal
        XCTAssertEqual(HalfFloat.toFloat(0x3555), 0.33325195, accuracy: 1e-7)
        XCTAssertEqual(HalfFloat.toFloat(0x0000), 0)
        XCTAssertEqual(HalfFloat.toFloat(0x8000).sign, .minus)
        XCTAssertEqual(HalfFloat.toFloat(0x7C00), .infinity)
        XCTAssertEqual(HalfFloat.toFloat(0xFC00), -.infinity)
        XCTAssertTrue(HalfFloat.toFloat(0x7E00).isNaN)
    }
}
