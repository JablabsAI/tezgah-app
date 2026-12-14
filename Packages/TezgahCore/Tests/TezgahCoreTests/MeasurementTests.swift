import XCTest
import TezgahCore

final class MeasurementTests: XCTestCase {
    func testSquareMeasurement() {
        let m = CounterMeasurement(polygon: [Point2(0, 0), Point2(1.2, 0), Point2(1.2, 1.2), Point2(0, 1.2)])
        XCTAssertEqual(m.area, 1.44, accuracy: 1e-5)
        XCTAssertEqual(m.edgeLengths.count, 4)
        for length in m.edgeLengths { XCTAssertEqual(length, 1.2, accuracy: 1e-6) }
        XCTAssertEqual(m.perimeter, 4.8, accuracy: 1e-5)
        XCTAssertEqual(m.longestEdge, 1.2, accuracy: 1e-6)
    }

    func testLShapeMeasurement() {
        let l = [Point2(0, 0), Point2(2, 0), Point2(2, 0.6), Point2(0.6, 0.6), Point2(0.6, 2), Point2(0, 2)]
        let m = CounterMeasurement(polygon: l)
        XCTAssertEqual(m.area, 2.04, accuracy: 1e-5)
        let expected: [Double] = [2, 0.6, 1.4, 1.4, 0.6, 2]
        XCTAssertEqual(m.edgeLengths.count, expected.count)
        for (got, want) in zip(m.edgeLengths, expected) { XCTAssertEqual(got, want, accuracy: 1e-5) }
        XCTAssertEqual(m.perimeter, 8.0, accuracy: 1e-5)
    }

    func testClockwiseGivesSameArea() {
        let cw = [Point2(0, 1.2), Point2(1.2, 1.2), Point2(1.2, 0), Point2(0, 0)]
        XCTAssertEqual(CounterMeasurement(polygon: cw).area, 1.44, accuracy: 1e-5)
    }

    func testOpenPolylineSegments() {
        let lengths = CounterMeasurement.segmentLengths([Point2(0, 0), Point2(3, 4), Point2(3, 0)])
        XCTAssertEqual(lengths.count, 2)
        XCTAssertEqual(lengths[0], 5, accuracy: 1e-6)
        XCTAssertEqual(lengths[1], 4, accuracy: 1e-6)
        XCTAssertEqual(CounterMeasurement.segmentLengths([Point2(1, 1)]), [])
    }

    func testFewerThanThreePointsHasNoArea() {
        let m = CounterMeasurement(polygon: [Point2(0, 0), Point2(1, 0)])
        XCTAssertEqual(m.area, 0)
        XCTAssertEqual(CounterMeasurement(polygon: []).edgeLengths, [])
    }

    func testEdgeMidpoints() {
        let mids = CounterMeasurement.edgeMidpoints([Point2(0, 0), Point2(2, 0), Point2(2, 2)])
        XCTAssertEqual(mids, [Point2(1, 0), Point2(2, 1), Point2(1, 1)])
    }
}
