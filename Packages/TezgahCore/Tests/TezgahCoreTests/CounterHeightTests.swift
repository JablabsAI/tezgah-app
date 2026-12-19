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
        XCTAssertTrue(HitSource.cameraHeight.isApproximate)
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
        XCTAssertFalse(CounterHeight.isRejectionFinal(source: .cameraHeight, hasDepth: true))
    }

    func testInfinitePlaneIsHeightChecked() {
        XCTAssertTrue(CounterHeight.filterSettings(for: .infinitePlane, base: settings).heightCheckUnclassifiedPlanes)
        XCTAssertFalse(CounterHeight.filterSettings(for: .plane, base: settings).heightCheckUnclassifiedPlanes)
        XCTAssertFalse(CounterHeight.filterSettings(for: .estimated, base: settings).heightCheckUnclassifiedPlanes)
        // QA-2: infinite planes height-check tables too; other sources keep the table class decisive.
        XCTAssertTrue(CounterHeight.filterSettings(for: .infinitePlane, base: settings).heightCheckTables)
        XCTAssertFalse(CounterHeight.filterSettings(for: .plane, base: settings).heightCheckTables)

        // Unclassified floor plane (y -1.3, floor -1.3), hit through the white countertop:
        // QA-7: even inside its real extent it is rejected now (h = 0 < minHeight / 2), and extended to
        // infinity as well.
        let base = SurfaceFilter.decide(pointY: -1.3, planeClass: .unknown, meshClass: nil, floorY: -1.3, settings: settings)
        XCTAssertEqual(base, .rejected(.height(0)))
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

    // MARK: QA-1 / QA-3: floor unknown (camera band, floor candidate, camera height)

    func testWhiteCounterOverUnknownFloorLandsAtCounterHeight() {
        // Device without LiDAR, white countertop ARKit cannot see. Camera at y 0, real floor 1.4 m below;
        // only a small floor patch (0.2 m²) is detected, so the floor is unknown (too small).
        let planes = [plane(-1.4, 0.2)]
        XCTAssertNil(SurfaceFilter.floorY(planes: planes, cameraY: 0, settings: settings))
        // 1. The floor patch extended under the tap (infinite plane) is rejected: 1.4 m below the camera.
        let infinite = SurfaceFilter.decide(
            pointY: -1.4, planeClass: .unknown, meshClass: nil, floorY: nil, cameraY: 0,
            settings: CounterHeight.filterSettings(for: .infinitePlane, base: settings)
        )
        guard case .rejected(.cameraDrop(let drop)) = infinite else {
            return XCTFail("expected a camera band rejection, got \(infinite)")
        }
        XCTAssertEqual(drop, 1.4, accuracy: 1e-5)
        // ... and that rejection alone does not tell the user "zemin" (QA-5).
        XCTAssertFalse(CounterHeight.reportsRejection(source: .infinitePlane))
        // 2. Fallback: floor candidate -1.4 (>= 0.6 below the camera), countertop 0.9 above it = -0.5
        //    (0.5 below the camera: in the 0.15...0.90 band).
        let fallback = CounterHeight.fallbackPlane(
            rememberedY: nil, planes: planes, floorY: nil, cameraY: 0, settings: settings,
            assumedHeight: 0.9, floorCandidateMinDrop: 0.6, assumedCameraAboveCounter: 0.45
        )
        XCTAssertEqual(fallback?.source, .assumedHeight)
        XCTAssertEqual(fallback!.y, -0.5, accuracy: 1e-5)
        // 3. Ray (0, -0.5, -1) from the camera meets y -0.5 at t = 1: (0, -0.5, -1), 1.118 m away.
        //    The old chain put the corner on the floor: t = 2.8 -> z = -2.8, i.e. 2.8x too long edges and
        //    (1.4 / 0.5)² = 7.84x the area (QA-1).
        let p = CounterHeight.intersect(
            origin: Point3(0, 0, 0), direction: Point3(0, -0.5, -1), planeY: fallback!.y, maxDistance: 4
        )
        XCTAssertEqual(p!.z, -1.0, accuracy: 1e-5)
        XCTAssertEqual(p!.y, -0.5, accuracy: 1e-5)
    }

    func testFloorCandidateMustGiveAPlausibleCounter() {
        // Plane 1.0 m below the camera (e.g. a coffee table, unclassified): not in the band itself,
        // and a countertop 0.9 above it would be only 0.1 m below the camera -> no floor candidate.
        XCTAssertNil(CounterHeight.floorCandidateY(
            planes: [plane(-1.0, 0.5)], cameraY: 0, minDrop: 0.6, assumedHeight: 0.9, settings: settings
        ))
        // Lowest unclassified plane wins; classified ones (seat) and tables are no floor candidates.
        XCTAssertEqual(CounterHeight.floorCandidateY(
            planes: [plane(-1.3, 0.1), plane(-1.5, 0.1, .seat), plane(-1.45, 0.4, .table), plane(-1.35, 0.05, .unknown)],
            cameraY: 0, minDrop: 0.6, assumedHeight: 0.9, settings: settings
        )!, -1.35, accuracy: 1e-6)
        // -> last resort: camera height - 0.45.
        let p = CounterHeight.fallbackPlane(
            rememberedY: nil, planes: [plane(-1.0, 0.5)], floorY: nil, cameraY: 0, settings: settings,
            assumedHeight: 0.9, floorCandidateMinDrop: 0.6, assumedCameraAboveCounter: 0.45
        )
        XCTAssertEqual(p?.source, .cameraHeight)
        XCTAssertEqual(p!.y, -0.45, accuracy: 1e-6)
    }

    func testCameraHeightFallbackWithoutAnyPlane() {
        // QA-3: nothing known at all -> camera y 1.2 - 0.45 = 0.75 (instead of "not found").
        let p = CounterHeight.fallbackPlane(
            rememberedY: nil, planes: [], floorY: nil, cameraY: 1.2, settings: settings,
            assumedHeight: 0.9, floorCandidateMinDrop: 0.6, assumedCameraAboveCounter: 0.45
        )
        XCTAssertEqual(p?.source, .cameraHeight)
        XCTAssertEqual(p!.y, 0.75, accuracy: 1e-6)
        // Without the camera-height setting (old callers) nothing is known.
        XCTAssertNil(CounterHeight.fallbackPlane(
            rememberedY: nil, planes: [], floorY: nil, cameraY: 1.2, settings: settings, assumedHeight: 0.9
        ))
    }

    func testFloorUnknownBandPlaneIsTheCountertopCandidate() {
        // Camera y 0: unclassified plane 0.62 below (in the band) -> countertop height -0.62.
        XCTAssertEqual(CounterHeight.planeCandidateY(
            planes: [plane(-0.62, 2.0), plane(-1.4, 0.2)], floorY: nil, cameraY: 0, settings: settings
        )!, -0.62, accuracy: 1e-6)
        // A table in the band is preferred over a bigger unclassified plane.
        XCTAssertEqual(CounterHeight.planeCandidateY(
            planes: [plane(-0.62, 2.0), plane(-0.5, 0.4, .table)], floorY: nil, cameraY: 0, settings: settings
        )!, -0.5, accuracy: 1e-6)
        // Seat in the band / table far below the camera: no candidate.
        XCTAssertNil(CounterHeight.planeCandidateY(
            planes: [plane(-0.5, 1.0, .seat), plane(-1.0, 1.0, .table)], floorY: nil, cameraY: 0, settings: settings
        ))
        let p = CounterHeight.fallbackPlane(
            rememberedY: nil, planes: [plane(-0.62, 2.0)], floorY: nil, cameraY: 0, settings: settings,
            assumedHeight: 0.9, floorCandidateMinDrop: 0.6, assumedCameraAboveCounter: 0.45
        )
        XCTAssertEqual(p, CounterHeightPlane(y: -0.62, source: .rememberedHeight))
    }

    func testCounterSurfaceKnownUsesTheCameraBand() {
        // QA-1: floor unknown, the only plane is the floor patch 1.4 m below the camera -> not the countertop
        // (the "put a book on it" tip may show).
        XCTAssertFalse(CounterHeight.isCounterSurfaceKnown(
            rememberedY: nil, planes: [plane(-1.4, 0.2)], floorY: nil, cameraY: 0, settings: settings
        ))
        XCTAssertTrue(CounterHeight.isCounterSurfaceKnown(
            rememberedY: nil, planes: [plane(-0.5, 0.8)], floorY: nil, cameraY: 0, settings: settings
        ))
        // Coffee table 1.0 m below the camera: out of the band.
        XCTAssertFalse(CounterHeight.isCounterSurfaceKnown(
            rememberedY: nil, planes: [plane(-1.0, 0.8, .table)], floorY: nil, cameraY: 0, settings: settings
        ))
        // A remembered height the known floor contradicts (0.05 m above it) does not count.
        XCTAssertFalse(CounterHeight.isCounterSurfaceKnown(
            rememberedY: -1.25, planes: [], floorY: -1.3, settings: settings
        ))
        XCTAssertTrue(CounterHeight.isCounterSurfaceKnown(
            rememberedY: -0.42, planes: [], floorY: -1.3, settings: settings
        ))
    }

    // MARK: QA-2: dining table / coffee table

    func testDiningAndCoffeeTablesAreNotTheCountertop() {
        // Floor -1.3: dining table -0.55 (0.75 m, biggest), coffee table -0.85 (0.45 m),
        // unclassified countertop -0.4 (0.90 m).
        let planes = [plane(-1.3, 4.0, .floor), plane(-0.55, 1.5, .table), plane(-0.85, 0.8, .table), plane(-0.4, 0.6)]
        XCTAssertEqual(CounterHeight.planeCandidateY(planes: planes, floorY: -1.3, settings: settings)!, -0.4, accuracy: 1e-6)
        // Only the two tables: no candidate -> floor + 0.90 = -0.4 (assumed).
        let tablesOnly = [plane(-1.3, 4.0, .floor), plane(-0.55, 1.5, .table), plane(-0.85, 0.8, .table)]
        XCTAssertNil(CounterHeight.planeCandidateY(planes: tablesOnly, floorY: -1.3, settings: settings))
        let p = CounterHeight.fallbackPlane(
            rememberedY: nil, planes: tablesOnly, floorY: -1.3, settings: settings, assumedHeight: 0.9
        )
        XCTAssertEqual(p?.source, .assumedHeight)
        XCTAssertEqual(p!.y, -0.4, accuracy: 1e-6)
        // A table at countertop height wins over a bigger unclassified plane in range.
        XCTAssertEqual(CounterHeight.planeCandidateY(
            planes: [plane(-0.42, 0.5, .table), plane(-0.38, 2.0)], floorY: -1.3, settings: settings
        )!, -0.42, accuracy: 1e-6)
    }

    func testTableExtendedUnderTheCounterIsHeightChecked() {
        let infinite = CounterHeight.filterSettings(for: .infinitePlane, base: settings)
        // Floor -1.3. Dining table (0.75 m) / coffee table (0.45 m) extended without bounds: rejected.
        guard case .rejected(.height(let dining)) = SurfaceFilter.decide(
            pointY: -0.55, planeClass: .table, meshClass: nil, floorY: -1.3, settings: infinite
        ) else { return XCTFail("dining table must be rejected") }
        XCTAssertEqual(dining, 0.75, accuracy: 1e-5)
        guard case .rejected(.height(let coffee)) = SurfaceFilter.decide(
            pointY: -0.85, planeClass: .table, meshClass: nil, floorY: -1.3, settings: infinite
        ) else { return XCTFail("coffee table must be rejected") }
        XCTAssertEqual(coffee, 0.45, accuracy: 1e-5)
        // Countertop-height table: accepted as table.
        XCTAssertEqual(
            SurfaceFilter.decide(pointY: -0.4, planeClass: .table, meshClass: nil, floorY: -1.3, settings: infinite),
            .accepted(.table)
        )
        // Tapped inside the table's real extent (plane source): the user means that surface.
        XCTAssertEqual(
            SurfaceFilter.decide(pointY: -0.55, planeClass: .table, meshClass: nil, floorY: -1.3, settings: settings),
            .accepted(.table)
        )
        // Floor unknown, camera y 0.15 (1.45 m above the real floor): coffee table 1.0 m below the camera
        // is out of the band; dining table 0.70 m below is in it (only a known floor can tell).
        guard case .rejected(.cameraDrop(let drop)) = SurfaceFilter.decide(
            pointY: -0.85, planeClass: .table, meshClass: nil, floorY: nil, cameraY: 0.15, settings: infinite
        ) else { return XCTFail("coffee table must be rejected by the camera band") }
        XCTAssertEqual(drop, 1.0, accuracy: 1e-5)
        XCTAssertEqual(
            SurfaceFilter.decide(pointY: -0.55, planeClass: .table, meshClass: nil, floorY: nil, cameraY: 0.15, settings: infinite),
            .accepted(.table)
        )
    }

    // MARK: QA-1: what is remembered / "yaklaşık"

    func testHitQuality() {
        let unchecked = HitQuality(source: .infinitePlane, acceptance: .unverified)
        XCTAssertFalse(unchecked.isRememberable)
        XCTAssertTrue(unchecked.isApproximate)
        let band = HitQuality(source: .estimated, acceptance: .cameraBand)
        XCTAssertTrue(band.isRememberable)
        XCTAssertFalse(band.isApproximate)
        let fallback = HitQuality(source: .rememberedHeight, acceptance: .unverified)
        XCTAssertFalse(fallback.isRememberable)
        XCTAssertTrue(fallback.isApproximate)
        XCTAssertTrue(HitQuality(source: .plane, acceptance: .table).isRememberable)
        XCTAssertTrue(HitQuality(source: .plane, acceptance: .heightInRange).isRememberable)

        let verified = [HitQuality(source: .plane, acceptance: .table), HitQuality(source: .estimated, acceptance: .heightInRange)]
        XCTAssertFalse(CounterHeight.isMeasurementApproximate(hasLiDAR: true, hits: verified))
        XCTAssertTrue(CounterHeight.isMeasurementApproximate(hasLiDAR: true, hits: verified + [unchecked]))
        XCTAssertTrue(CounterHeight.isMeasurementApproximate(hasLiDAR: false, hits: verified))
    }

    func testRejectionReporting() {
        XCTAssertTrue(CounterHeight.reportsRejection(source: .plane))
        XCTAssertTrue(CounterHeight.reportsRejection(source: .estimated))
        XCTAssertFalse(CounterHeight.reportsRejection(source: .infinitePlane))
        XCTAssertFalse(CounterHeight.reportsRejection(source: .rememberedHeight))
        XCTAssertFalse(CounterHeight.reportsRejection(source: .assumedHeight))
        XCTAssertFalse(CounterHeight.reportsRejection(source: .cameraHeight))
    }
}
