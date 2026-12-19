import XCTest
import TezgahCore

/// Realistic photo (v4) light transfer. Expected values by hand (0.4^0.8 = 0.480450, 1.6^0.8 = 1.456451).
final class ShadingMapTests: XCTestCase {
    /// No blur: radius fractions 0.
    private func settings(minGain: Float = 0.45, maxGain: Float = 1.6) -> ShadingSettings {
        ShadingSettings(
            shadingRadiusFraction: 0, exponent: 0.8, minGain: minGain, maxGain: maxGain,
            highlightRadiusFraction: 0, highlightThreshold: 1.3, highlightStrength: 0.5
        )
    }

    func testMaskedMean() throws {
        XCTAssertEqual(try XCTUnwrap(ShadingMap.maskedMean([1, 2, 3, 4], weights: [1, 0, 1, 0])), 2, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(ShadingMap.maskedMean([1, 3], weights: [0.25, 0.75])), 2.5, accuracy: 1e-6)
        XCTAssertNil(ShadingMap.maskedMean([1, 2], weights: [0, 0]))
        XCTAssertNil(ShadingMap.maskedMean([1, 2], weights: [1]))
    }

    func testBoxBlurShrinksAtTheBorders() {
        // 5 x 1, radius 1: [0, 0, 5, 0, 0] -> [0, 5/3, 5/3, 5/3, 0] (edges average 2 cells).
        let out = ShadingMap.boxBlur([0, 0, 5, 0, 0], width: 5, height: 1, radius: 1)
        let expected: [Float] = [0, 5.0 / 3, 5.0 / 3, 5.0 / 3, 0]
        for (a, b) in zip(out, expected) { XCTAssertEqual(a, b, accuracy: 1e-5) }
        // Vertical pass, 1 x 3 column: [3, 0, 0] -> [1.5, 1, 0].
        let column = ShadingMap.boxBlur([3, 0, 0], width: 1, height: 3, radius: 1)
        XCTAssertEqual(column[0], 1.5, accuracy: 1e-6)
        XCTAssertEqual(column[1], 1, accuracy: 1e-6)
        XCTAssertEqual(column[2], 0, accuracy: 1e-6)
        // Radius 0: unchanged.
        XCTAssertEqual(ShadingMap.boxBlur([1, 2, 3], width: 3, height: 1, radius: 0), [1, 2, 3])
    }

    func testMaskedSmoothIgnoresLightOutsideTheMask() {
        // Countertop 0.5 on the left, bright wall 0.9 on the right (outside the mask).
        let out = ShadingMap.maskedSmooth(
            [0.5, 0.5, 0.5, 0.9, 0.9, 0.9], mask: [1, 1, 1, 0, 0, 0], width: 6, height: 1, radius: 2, fallback: 0.7
        )
        for i in 0..<3 { XCTAssertEqual(out[i], 0.5, accuracy: 1e-5) }
    }

    func testUniformLightGivesUnitGain() throws {
        let r = try XCTUnwrap(ShadingMap.compute(
            luma: [Float](repeating: 0.5, count: 12), mask: [Float](repeating: 1, count: 12),
            width: 4, height: 3, settings: ShadingSettings()
        ))
        XCTAssertEqual(r.mean, 0.5, accuracy: 1e-6)
        for g in r.gain { XCTAssertEqual(g, 1, accuracy: 1e-5) }
        for h in r.highlight { XCTAssertEqual(h, 0, accuracy: 1e-6) }
    }

    func testGainFollowsTheShadingWithExponentAndClamp() throws {
        // Mean 0.5; ratios 0.4 and 1.6 -> 0.4^0.8 = 0.480450, 1.6^0.8 = 1.456451.
        let r = try XCTUnwrap(ShadingMap.compute(luma: [0.2, 0.8], mask: [1, 1], width: 2, height: 1, settings: settings()))
        XCTAssertEqual(r.gain[0], 0.480450, accuracy: 1e-4)
        XCTAssertEqual(r.gain[1], 1.456451, accuracy: 1e-4)
        // Clamped to 0.5 ... 1.2.
        let c = try XCTUnwrap(ShadingMap.compute(
            luma: [0.2, 0.8], mask: [1, 1], width: 2, height: 1, settings: settings(minGain: 0.5, maxGain: 1.2)
        ))
        XCTAssertEqual(c.gain[0], 0.5, accuracy: 1e-6)
        XCTAssertEqual(c.gain[1], 1.2, accuracy: 1e-6)
    }

    func testHighlightOnlyAboveTheThreshold() throws {
        // Mean 0.75, threshold 1.3 * 0.75 = 0.975, strength 0.5: 1.5 -> 0.5 * 0.525 = 0.2625.
        let r = try XCTUnwrap(ShadingMap.compute(
            luma: [0.5, 0.5, 0.5, 1.5], mask: [1, 1, 1, 1], width: 4, height: 1, settings: settings()
        ))
        XCTAssertEqual(r.mean, 0.75, accuracy: 1e-6)
        XCTAssertEqual(r.highlight[0], 0, accuracy: 1e-6)
        XCTAssertEqual(r.highlight[3], 0.2625, accuracy: 1e-5)
    }

    func testOutsideTheMaskIsNeutralAndNoMaskIsNil() throws {
        let r = try XCTUnwrap(ShadingMap.compute(luma: [0.2, 3.0], mask: [1, 0], width: 2, height: 1, settings: settings()))
        XCTAssertEqual(r.gain[1], 1)
        XCTAssertEqual(r.highlight[1], 0)
        XCTAssertNil(ShadingMap.compute(luma: [0.2, 0.3], mask: [0, 0], width: 2, height: 1, settings: settings()))
        XCTAssertNil(ShadingMap.compute(luma: [0.2], mask: [1, 1], width: 2, height: 1, settings: settings()))
    }

    func testRadiusFromFraction() {
        // 4 % of a 240-cell short side = 9.6 -> 10.
        XCTAssertEqual(ShadingMap.radius(fraction: 0.04, width: 320, height: 240), 10)
        XCTAssertEqual(ShadingMap.radius(fraction: 0, width: 320, height: 240), 0)
    }
}
