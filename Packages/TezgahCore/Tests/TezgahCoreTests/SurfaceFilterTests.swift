import XCTest
import TezgahCore

final class SurfaceFilterTests: XCTestCase {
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

    // MARK: Floor (Android HeightFilterTest cases + classification)

    func testFloorIsLowestBigPlaneFarBelowCamera() {
        // Camera at 0.3, floor at -1.2 (1.5 m below), counter at -0.3, small shelf at -1.5 (too small).
        let planes = [plane(-0.3, 1.2), plane(-1.2, 3.0), plane(-1.5, 0.05)]
        XCTAssertEqual(SurfaceFilter.floorY(planes: planes, cameraY: 0.3, settings: settings)!, -1.2, accuracy: 1e-6)
    }

    func testCounterAloneIsNotTheFloor() {
        // Only the countertop is known, 0.6 m below the camera (< 1.1): floor unknown -> filter off.
        let floor = SurfaceFilter.floorY(planes: [plane(-0.6, 1.5)], cameraY: 0, settings: settings)
        XCTAssertNil(floor)
        XCTAssertTrue(SurfaceFilter.isHeightAllowed(pointY: -0.6, floorY: floor, minHeight: 0.8, maxHeight: 1.0))
    }

    func testClassifiedFloorWinsEvenWhenSmallOrNearCamera() {
        // A big unclassified plane lower down (-1.6) loses to the plane ARKit calls floor (-1.3, small).
        let planes = [plane(-1.6, 2.0), plane(-1.3, 0.1, .floor), plane(-0.4, 1.0, .table)]
        XCTAssertEqual(SurfaceFilter.floorY(planes: planes, cameraY: 0, settings: settings)!, -1.3, accuracy: 1e-6)
        // Lowest of several floors.
        let floors = [plane(-1.25, 0.5, .floor), plane(-1.31, 0.5, .floor)]
        XCTAssertEqual(SurfaceFilter.floorY(planes: floors, cameraY: 0, settings: settings)!, -1.31, accuracy: 1e-6)
    }

    func testPlanesClassifiedAsOtherThingsAreNotTheFloor() {
        // Big seat / table far below the camera are not taken for the floor; unknown-class plane is.
        let planes = [plane(-1.5, 1.0, .seat), plane(-1.4, 1.0, .table), plane(-1.2, 1.0, .unknown)]
        XCTAssertEqual(SurfaceFilter.floorY(planes: planes, cameraY: 0, settings: settings)!, -1.2, accuracy: 1e-6)
        XCTAssertNil(SurfaceFilter.floorY(planes: [plane(-1.5, 1.0, .seat)], cameraY: 0, settings: settings))
    }

    func testFloorAreaLimitIsInclusive() {
        XCTAssertEqual(SurfaceFilter.floorY(planes: [plane(-1.3, 0.3)], cameraY: 0, settings: settings)!, -1.3, accuracy: 1e-6)
        XCTAssertNil(SurfaceFilter.floorY(planes: [plane(-1.3, 0.29)], cameraY: 0, settings: settings))
        XCTAssertNil(SurfaceFilter.floorY(planes: [], cameraY: 0, settings: settings))
    }

    // MARK: Height

    func testAllowedHeights() {
        let floor: Float = -1.3
        XCTAssertTrue(SurfaceFilter.isHeightAllowed(pointY: -0.4, floorY: floor, minHeight: 0.8, maxHeight: 1.0))   // 0.90
        XCTAssertTrue(SurfaceFilter.isHeightAllowed(pointY: -0.5, floorY: floor, minHeight: 0.8, maxHeight: 1.0))   // 0.80
        XCTAssertTrue(SurfaceFilter.isHeightAllowed(pointY: -0.3, floorY: floor, minHeight: 0.8, maxHeight: 1.0))   // 1.00
        XCTAssertFalse(SurfaceFilter.isHeightAllowed(pointY: -1.3, floorY: floor, minHeight: 0.8, maxHeight: 1.0))  // floor
        XCTAssertFalse(SurfaceFilter.isHeightAllowed(pointY: -0.6, floorY: floor, minHeight: 0.8, maxHeight: 1.0))  // 0.70
        XCTAssertFalse(SurfaceFilter.isHeightAllowed(pointY: -0.2, floorY: floor, minHeight: 0.8, maxHeight: 1.0))  // 1.10
    }

    // MARK: Decision

    func testPlaneClassesThatAreNeverACounterAreRejected() {
        for c in [SurfaceClass.floor, .ceiling, .seat, .wall, .window, .door] {
            // Even at a perfect countertop height and with a table-classified mesh.
            let d = SurfaceFilter.decide(pointY: -0.4, planeClass: c, meshClass: .table, floorY: -1.3, settings: settings)
            XCTAssertEqual(d, .rejected(.classified(c)), "\(c)")
            XCTAssertFalse(d.isAccepted)
        }
    }

    func testTablePlaneIsAcceptedAtAnyHeight() {
        // 0.70 m above the floor would fail the height filter; the table class wins.
        let d = SurfaceFilter.decide(pointY: -0.6, planeClass: .table, meshClass: nil, floorY: -1.3, settings: settings)
        XCTAssertEqual(d, .accepted(.table))
        XCTAssertTrue(d.isAccepted)
    }

    func testUnknownPlaneAcceptedWithoutHeightCheckByDefault() {
        // 1.30 m above the floor (would fail), but unclassified planes are accepted (v2-b decision).
        let d = SurfaceFilter.decide(pointY: 0, planeClass: .unknown, meshClass: nil, floorY: -1.3, settings: settings)
        XCTAssertEqual(d, .accepted(.unverified))
    }

    func testUnknownPlaneHeightCheckedWhenConfigured() {
        var strict = settings
        strict.heightCheckUnclassifiedPlanes = true
        XCTAssertEqual(
            SurfaceFilter.decide(pointY: -0.4, planeClass: .unknown, meshClass: nil, floorY: -1.3, settings: strict),
            .accepted(.heightInRange)
        )
        let rejected = SurfaceFilter.decide(pointY: -1.0, planeClass: .unknown, meshClass: nil, floorY: -1.3, settings: strict)
        guard case .rejected(.height(let h)) = rejected else {
            return XCTFail("expected height rejection, got \(rejected)")
        }
        XCTAssertEqual(h, 0.3, accuracy: 1e-5)
    }

    func testEstimatedPlaneUsesHeightFilter() {
        // No plane class (estimated plane / no classification support).
        XCTAssertEqual(
            SurfaceFilter.decide(pointY: -0.42, planeClass: nil, meshClass: nil, floorY: -1.3, settings: settings),
            .accepted(.heightInRange)
        ) // 0.88 m
        let onFloor = SurfaceFilter.decide(pointY: -1.29, planeClass: nil, meshClass: nil, floorY: -1.3, settings: settings)
        guard case .rejected(.height(let h)) = onFloor else {
            return XCTFail("expected height rejection, got \(onFloor)")
        }
        XCTAssertEqual(h, 0.01, accuracy: 1e-5)
        // Floor unknown: accepted, unverified.
        XCTAssertEqual(
            SurfaceFilter.decide(pointY: -1.29, planeClass: nil, meshClass: nil, floorY: nil, settings: settings),
            .accepted(.unverified)
        )
    }

    func testMeshClassification() {
        // Mesh floor rejects even when the floor height is unknown.
        XCTAssertEqual(
            SurfaceFilter.decide(pointY: -1.3, planeClass: nil, meshClass: .floor, floorY: nil, settings: settings),
            .rejected(.classified(.floor))
        )
        // Mesh table accepts outside the height range (1.10 m bar counter).
        XCTAssertEqual(
            SurfaceFilter.decide(pointY: -0.2, planeClass: nil, meshClass: .table, floorY: -1.3, settings: settings),
            .accepted(.table)
        )
        // Mesh table also confirms an unclassified plane.
        XCTAssertEqual(
            SurfaceFilter.decide(pointY: -0.2, planeClass: .unknown, meshClass: .table, floorY: -1.3, settings: settings),
            .accepted(.table)
        )
        // Other mesh classes are ignored (noisy): falls through to the height filter.
        XCTAssertEqual(
            SurfaceFilter.decide(pointY: -0.4, planeClass: nil, meshClass: .seat, floorY: -1.3, settings: settings),
            .accepted(.heightInRange)
        )
        XCTAssertEqual(
            SurfaceFilter.decide(pointY: -0.4, planeClass: nil, meshClass: .unknown, floorY: -1.3, settings: settings),
            .accepted(.heightInRange)
        )
    }

    // MARK: Mesh vote

    func testDominantClass() {
        XCTAssertNil(SurfaceFilter.dominantClass([], minShare: 0.5))
        // 3 table / 1 floor = 75 % table.
        XCTAssertEqual(SurfaceFilter.dominantClass([.table, .floor, .table, .table], minShare: 0.5), .table)
        // 2 floor / 2 table / 1 unknown = 40 % each: below 50 %.
        XCTAssertNil(SurfaceFilter.dominantClass([.floor, .table, .floor, .table, .unknown], minShare: 0.5))
        // Same input with 40 % threshold: tie broken by allCases order (floor before table).
        XCTAssertEqual(SurfaceFilter.dominantClass([.floor, .table, .floor, .table, .unknown], minShare: 0.4), .floor)
        // Exactly 50 % passes a 0.5 threshold.
        XCTAssertEqual(SurfaceFilter.dominantClass([.unknown, .table], minShare: 0.5), .unknown)
        XCTAssertEqual(SurfaceFilter.dominantClass([.seat], minShare: 1.0), .seat)
    }

    func testNeverCounterFlags() {
        XCTAssertFalse(SurfaceClass.table.isNeverCounter)
        XCTAssertFalse(SurfaceClass.unknown.isNeverCounter)
        XCTAssertEqual(SurfaceClass.allCases.filter(\.isNeverCounter).count, 6)
    }

    // MARK: QA-1: floor unknown -> countertop band below the camera

    func testCameraBandWhileFloorUnknown() {
        // Camera y 0, band 0.15...0.90 m below it (inclusive, 1 mm slack).
        func decide(_ y: Float, _ c: SurfaceClass? = nil) -> SurfaceDecision {
            SurfaceFilter.decide(pointY: y, planeClass: c, meshClass: nil, floorY: nil, cameraY: 0, settings: settings)
        }
        XCTAssertEqual(decide(-0.5), .accepted(.cameraBand))          // estimated point 0.50 below
        XCTAssertEqual(decide(-0.5, .unknown), .accepted(.cameraBand)) // unclassified plane
        XCTAssertEqual(decide(-0.15), .accepted(.cameraBand))         // limits are inclusive
        XCTAssertEqual(decide(-0.9), .accepted(.cameraBand))
        guard case .rejected(.cameraDrop(let floorDrop)) = decide(-1.4) else {
            return XCTFail("the floor 1.4 m below the camera must be rejected")
        }
        XCTAssertEqual(floorDrop, 1.4, accuracy: 1e-5)
        guard case .rejected(.cameraDrop(let nearDrop)) = decide(-0.1, .unknown) else {
            return XCTFail("a surface 0.1 m below the camera is no countertop")
        }
        XCTAssertEqual(nearDrop, 0.1, accuracy: 1e-5)
        guard case .rejected(.cameraDrop) = decide(-0.95) else {
            return XCTFail("0.95 m below the camera is outside the band")
        }
        // Classes still come first: seat rejected, LiDAR floor rejected, table accepted (plane source).
        XCTAssertEqual(decide(-0.5, .seat), .rejected(.classified(.seat)))
        XCTAssertEqual(decide(-1.4, .table), .accepted(.table))
        XCTAssertEqual(
            SurfaceFilter.decide(pointY: -0.5, planeClass: nil, meshClass: .floor, floorY: nil, cameraY: 0, settings: settings),
            .rejected(.classified(.floor))
        )
        // Known floor: the band is not used (0.90 m above the floor, 1.4 m below the camera: accepted).
        XCTAssertEqual(
            SurfaceFilter.decide(pointY: -0.4, planeClass: nil, meshClass: nil, floorY: -1.3, cameraY: 1.0, settings: settings),
            .accepted(.heightInRange)
        )
        // No camera height: nothing to check (old behavior).
        XCTAssertEqual(
            SurfaceFilter.decide(pointY: -1.4, planeClass: nil, meshClass: nil, floorY: nil, settings: settings),
            .accepted(.unverified)
        )
    }

    func testAcceptanceVerification() {
        XCTAssertTrue(SurfaceAcceptance.table.isVerified)
        XCTAssertTrue(SurfaceAcceptance.heightInRange.isVerified)
        XCTAssertTrue(SurfaceAcceptance.cameraBand.isVerified)
        XCTAssertFalse(SurfaceAcceptance.unverified.isVerified)
    }

    // MARK: QA-7: unclassified plane right at the floor

    func testUnclassifiedPlaneAtTheFloorIsRejected() {
        // Floor -1.3. h < minHeight / 2 = 0.40 -> rejected even without the height check.
        guard case .rejected(.height(let h)) = SurfaceFilter.decide(
            pointY: -1.28, planeClass: .unknown, meshClass: nil, floorY: -1.3, settings: settings
        ) else { return XCTFail("unclassified plane 2 cm above the floor must be rejected") }
        XCTAssertEqual(h, 0.02, accuracy: 1e-5)
        guard case .rejected(.height) = SurfaceFilter.decide(
            pointY: -0.95, planeClass: .unknown, meshClass: nil, floorY: -1.3, settings: settings
        ) else { return XCTFail("0.35 m above the floor must be rejected") }
        // 0.45 m: not at the floor, not at countertop height -> accepted unverified (v2-b rule).
        XCTAssertEqual(
            SurfaceFilter.decide(pointY: -0.85, planeClass: .unknown, meshClass: nil, floorY: -1.3, settings: settings),
            .accepted(.unverified)
        )
        // 0.90 m: verified by the height.
        XCTAssertEqual(
            SurfaceFilter.decide(pointY: -0.4, planeClass: .unknown, meshClass: nil, floorY: -1.3, settings: settings),
            .accepted(.heightInRange)
        )
    }

    // MARK: QA-3: floor evidence / planes above the camera

    func testFloorEvidenceExplainsAMissingFloor() {
        XCTAssertEqual(SurfaceFilter.floorEvidence(planes: [], cameraY: 0, settings: settings), .missing(.noCandidates))
        XCTAssertEqual(
            SurfaceFilter.floorEvidence(planes: [plane(-1.5, 2.0, .seat)], cameraY: 0, settings: settings),
            .missing(.noCandidates)
        )
        // Only the countertop, 0.6 m below the camera.
        XCTAssertEqual(
            SurfaceFilter.floorEvidence(planes: [plane(-0.6, 1.5), plane(-0.4, 0.5)], cameraY: 0, settings: settings),
            .missing(.notFarBelowCamera(deepestDrop: 0.6))
        )
        // Floor patch far enough below, but small (0.2 m² < 0.3).
        XCTAssertEqual(
            SurfaceFilter.floorEvidence(planes: [plane(-1.3, 0.2), plane(-0.5, 1.0)], cameraY: 0, settings: settings),
            .missing(.tooSmall(biggestArea: 0.2))
        )
        XCTAssertEqual(
            SurfaceFilter.floorEvidence(planes: [plane(-1.2, 3.0), plane(-0.3, 1.2)], cameraY: 0.3, settings: settings),
            .bigLowPlane(y: -1.2)
        )
        XCTAssertEqual(
            SurfaceFilter.floorEvidence(planes: [plane(-1.3, 0.1, .floor), plane(-1.6, 2.0)], cameraY: 0, settings: settings),
            .classifiedFloor(y: -1.3)
        )
        XCTAssertNil(FloorEvidence.missing(.noCandidates).y)
        XCTAssertEqual(FloorEvidence.bigLowPlane(y: -1.2).y, -1.2)
    }

    func testPlanesAboveTheCameraAreIgnored() {
        // Camera y 0: wall cabinet underside 5 cm below / 0.3 above, ceiling-classified plane, countertop.
        let planes = [plane(-0.05, 0.4), plane(0.3, 0.6), plane(-1.3, 1.0, .ceiling), plane(-0.1, 0.2), plane(-0.5, 1.0, .table)]
        let below = SurfaceFilter.planesBelowCamera(planes, cameraY: 0, minDrop: 0.1)
        XCTAssertEqual(below, [plane(-0.1, 0.2), plane(-0.5, 1.0, .table)])
        XCTAssertTrue(SurfaceFilter.planesBelowCamera([plane(0.3, 0.6)], cameraY: 0, minDrop: 0.1).isEmpty)
    }

    func testCameraBandLimits() {
        XCTAssertEqual(settings.counterBelowCameraMin, 0.15)
        XCTAssertEqual(settings.counterBelowCameraMax, 0.90)
        XCTAssertFalse(settings.heightCheckTables)
        XCTAssertTrue(settings.isInCameraBand(drop: 0.15))
        XCTAssertTrue(settings.isInCameraBand(drop: 0.9))
        XCTAssertFalse(settings.isInCameraBand(drop: 0.14))
        XCTAssertFalse(settings.isInCameraBand(drop: 0.92))
        XCTAssertFalse(settings.isInCameraBand(drop: -0.2))
    }
}
