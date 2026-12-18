import XCTest
import TezgahCore

final class CounterHeightTests: XCTestCase {
    private let settings = SurfaceFilterSettings(
        minHeight: 0.80,
        maxHeight: 1.00,
        floorMinArea: 0.3,
        floorMinCameraDrop: 1.1,
        heightCheckUnclassifiedPlanes: false
    )

    private func plane(_ y: Float, _ area: Float, _ c: SurfaceClass? = nil) -> SurfacePlane {
        SurfacePlane(y: y, areaM2: area, surfaceClass: c)
    }

    // MARK: Sources

    func testApproximateSources() {
        XCTAssertFalse(HitSource.plane.isApproximate)
        XCTAssertFalse(HitSource.estimated.isApproximate)
        XCTAssertFalse(HitSource.infinitePlane.isApproximate)
        XCTAssertTrue(HitSource.rememberedHeight.isApproximate)
        XCTAssertTrue(HitSource.assumedHeight.isApproximate)
        XCTAssertEqual(HitSource.allCases.filter(\.isMeasured), [.plane, .estimated, .infinitePlane])
    }

    // MARK: Countertop plane candidate

    func testBiggestTablePlaneWins() {
        let planes = [plane(-0.4, 0.5, .table), plane(-0.45, 1.2, .table), plane(-1.3, 4.0, .floor)]
        XCTAssertEqual(CounterHeight.planeCandidateY(planes: planes, floorY: -1.3, settings: settings)!, -0.45, accuracy: 1e-6)
        // A table plane counts even when the floor is unknown.
        XCTAssertEqual(CounterHeight.planeCandidateY(planes: planes, floorY: nil, settings: settings)!, -0.45, accuracy: 1e-6)
    }

    func testBiggestPlaneAtCounterHeightWithoutTable() {
        // Floor -1.3. Heights: -0.4 -> 0.90 (ok, 1.0 m²), -0.38 -> 0.92 but seat (excluded),
        // -0.6 -> 0.70 (too low), -0.35 -> 0.95 (ok, smaller), floor itself 0.
        let planes = [
            plane(-1.3, 4.0),
            plane(-0.4, 1.0),
            plane(-0.38, 2.0, .seat),
            plane(-0.6, 3.0),
            plane(-0.35, 0.2, .unknown),
        ]
        XCTAssertEqual(CounterHeight.planeCandidateY(planes: planes, floorY: -1.3, settings: settings)!, -0.4, accuracy: 1e-6)
    }

    func testNoCandidateWithoutFloorOrTable() {
        XCTAssertNil(CounterHeight.planeCandidateY(planes: [plane(-0.4, 1.0)], floorY: nil, settings: settings))
        XCTAssertNil(CounterHeight.planeCandidateY(planes: [], floorY: -1.3, settings: settings))
    }

    // MARK: Fallback plane

    func testRememberedHeightFirst() {
        // Floor -1.3: remembered -0.42 is 0.88 above it -> used.
        let p = CounterHeight.fallbackPlane(
            rememberedY: -0.42, planes: [plane(-1.3, 4.0, .floor), plane(-0.4, 1.0, .table)],
            floorY: -1.3, settings: settings, assumedHeight: 0.9
        )
        XCTAssertEqual(p?.source, .rememberedHeight)
        XCTAssertEqual(p!.y, -0.42, accuracy: 1e-6)
    }

    func testRememberedHeightWithoutFloorIsTrusted() {
        let p = CounterHeight.fallbackPlane(rememberedY: -0.42, planes: [], floorY: nil, settings: settings, assumedHeight: 0.9)
        XCTAssertEqual(p, CounterHeightPlane(y: -0.42, source: .rememberedHeight))
    }

    func testWrongRememberedHeightFallsBackToAssumed() {
        // Floor -0.9: remembered -0.42 is only 0.48 above it -> ignored; no countertop plane
        // -> floor + 0.90 = 0.0, tagged assumed.
        let p = CounterHeight.fallbackPlane(
            rememberedY: -0.42, planes: [plane(-0.9, 3.0, .floor)],
            floorY: -0.9, settings: settings, assumedHeight: 0.9
        )
        XCTAssertEqual(p?.source, .assumedHeight)
        XCTAssertEqual(p!.y, 0.0, accuracy: 1e-6)
    }

    func testPlaneCandidateTaggedRemembered() {
        let p = CounterHeight.fallbackPlane(
            rememberedY: nil, planes: [plane(-1.3, 4.0), plane(-0.4, 1.0)],
            floorY: -1.3, settings: settings, assumedHeight: 0.9
        )
        XCTAssertEqual(p?.source, .rememberedHeight)
        XCTAssertEqual(p!.y, -0.4, accuracy: 1e-6)
    }

    func testAssumedHeightNeedsFloor() {
        let withFloor = CounterHeight.fallbackPlane(
            rememberedY: nil, planes: [plane(-1.3, 4.0)], floorY: -1.3, settings: settings, assumedHeight: 0.9
        )
        XCTAssertEqual(withFloor?.source, .assumedHeight)
        XCTAssertEqual(withFloor!.y, -0.4, accuracy: 1e-6)
        XCTAssertNil(CounterHeight.fallbackPlane(
            rememberedY: nil, planes: [plane(-0.5, 1.0)], floorY: nil, settings: settings, assumedHeight: 0.9
        ))
    }

    // MARK: Ray / plane

    func testRayMeetsCounterHeight() {
        // Camera 1.45 m above the floor, counter plane at 0.90, ray (0, -0.3, -1):
        // t = (0.9 - 1.45) / -0.3 = 1.833333 -> (0, 0.9, -1.833333), distance 1.833333 * sqrt(1.09) = 1.914058.
        let origin = Point3(0, 1.45, 0)
        let direction = Point3(0, -0.3, -1)
        let p = CounterHeight.intersect(origin: origin, direction: direction, planeY: 0.9, maxDistance: 4)
        XCTAssertNotNil(p)
        XCTAssertEqual(p!.x, 0, accuracy: 1e-5)
        XCTAssertEqual(p!.y, 0.9, accuracy: 1e-5)
        XCTAssertEqual(p!.z, -1.833333, accuracy: 1e-4)
        // Too far for a 1.9 m limit.
        XCTAssertNil(CounterHeight.intersect(origin: origin, direction: direction, planeY: 0.9, maxDistance: 1.9))
    }

    func testRayAwayFromPlane() {
        let origin = Point3(0, 0, 0)
        // Plane below, ray going up: behind the origin.
        XCTAssertNil(CounterHeight.intersect(origin: origin, direction: Point3(0, 1, -1), planeY: -0.5, maxDistance: 4))
        // Horizontal ray: parallel.
        XCTAssertNil(CounterHeight.intersect(origin: origin, direction: Point3(0, 0, -1), planeY: -0.5, maxDistance: 4))
        // 45° down: (0, -0.5, -0.5), distance 0.7071.
        let p = CounterHeight.intersect(origin: origin, direction: Point3(0, -1, -1), planeY: -0.5, maxDistance: 4)
        XCTAssertEqual(p!.z, -0.5, accuracy: 1e-6)
        XCTAssertNil(CounterHeight.intersect(origin: origin, direction: Point3(0, -1, -1), planeY: -0.5, maxDistance: 0.7))
    }

    // MARK: Chain rules

    func testRejectionFinality() {
        XCTAssertTrue(CounterHeight.isRejectionFinal(source: .plane, hasDepth: false))
        XCTAssertTrue(CounterHeight.isRejectionFinal(source: .plane, hasDepth: true))
        XCTAssertFalse(CounterHeight.isRejectionFinal(source: .estimated, hasDepth: false))
        XCTAssertTrue(CounterHeight.isRejectionFinal(source: .estimated, hasDepth: true))
        XCTAssertFalse(CounterHeight.isRejectionFinal(source: .infinitePlane, hasDepth: true))
        XCTAssertFalse(CounterHeight.isRejectionFinal(source: .rememberedHeight, hasDepth: false))
        XCTAssertFalse(CounterHeight.isRejectionFinal(source: .assumedHeight, hasDepth: false))
    }

    func testInfinitePlaneIsHeightChecked() {
        XCTAssertTrue(CounterHeight.filterSettings(for: .infinitePlane, base: settings).heightCheckUnclassifiedPlanes)
        XCTAssertFalse(CounterHeight.filterSettings(for: .plane, base: settings).heightCheckUnclassifiedPlanes)
        XCTAssertFalse(CounterHeight.filterSettings(for: .estimated, base: settings).heightCheckUnclassifiedPlanes)

        // Unclassified floor plane (y -1.3, floor -1.3), hit through the white countertop:
        // inside its real extent it is accepted (product rule v2-b), extended to infinity it is rejected.
        let base = SurfaceFilter.decide(pointY: -1.3, planeClass: .unknown, meshClass: nil, floorY: -1.3, settings: settings)
        XCTAssertEqual(base, .accepted(.unverified))
        let infinite = SurfaceFilter.decide(
            pointY: -1.3, planeClass: .unknown, meshClass: nil, floorY: -1.3,
            settings: CounterHeight.filterSettings(for: .infinitePlane, base: settings)
        )
        XCTAssertEqual(infinite, .rejected(.height(0)))
        // The countertop plane extended to infinity (0.9 above the floor) is accepted.
        let counter = SurfaceFilter.decide(
            pointY: -0.4, planeClass: .unknown, meshClass: nil, floorY: -1.3,
            settings: CounterHeight.filterSettings(for: .infinitePlane, base: settings)
        )
        XCTAssertEqual(counter, .accepted(.heightInRange))
    }

    func testCounterSurfaceKnown() {
        XCTAssertTrue(CounterHeight.isCounterSurfaceKnown(rememberedY: -0.4, planes: [], floorY: nil, settings: settings))
        // Only the floor is known: no countertop yet (tip after a while).
        XCTAssertFalse(CounterHeight.isCounterSurfaceKnown(
            rememberedY: nil, planes: [plane(-1.3, 4.0)], floorY: -1.3, settings: settings
        ))
        XCTAssertTrue(CounterHeight.isCounterSurfaceKnown(
            rememberedY: nil, planes: [plane(-1.3, 4.0), plane(-0.4, 0.3)], floorY: -1.3, settings: settings
        ))
        // Floor unknown: an unclassified plane may be the countertop; a seat may not.
        XCTAssertTrue(CounterHeight.isCounterSurfaceKnown(
            rememberedY: nil, planes: [plane(-0.5, 0.8, .unknown)], floorY: nil, settings: settings
        ))
        XCTAssertFalse(CounterHeight.isCounterSurfaceKnown(
            rememberedY: nil, planes: [plane(-0.5, 0.8, .seat)], floorY: nil, settings: settings
        ))
        XCTAssertFalse(CounterHeight.isCounterSurfaceKnown(rememberedY: nil, planes: [], floorY: nil, settings: settings))
    }

    func testMeasurementApproximate() {
        XCTAssertFalse(CounterHeight.isMeasurementApproximate(hasLiDAR: true, sources: [.plane, .estimated, .infinitePlane]))
        XCTAssertTrue(CounterHeight.isMeasurementApproximate(hasLiDAR: true, sources: [.plane, .assumedHeight]))
        XCTAssertTrue(CounterHeight.isMeasurementApproximate(hasLiDAR: true, sources: [.rememberedHeight]))
        XCTAssertTrue(CounterHeight.isMeasurementApproximate(hasLiDAR: false, sources: [.plane]))
        XCTAssertFalse(CounterHeight.isMeasurementApproximate(hasLiDAR: true, sources: []))
    }
}
