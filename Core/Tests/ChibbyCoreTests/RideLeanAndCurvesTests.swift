// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideLeanAndCurvesTests: XCTestCase {

    private func lean(_ speed: Double, _ from: Double, _ to: Double) -> Double? {
        Lean.estimate(speedMps: speed, fromBearing: from, toBearing: to, intervalMillis: 1_000)
    }

    func testGoldenTenDegreesPerSecondAtTwentyMetresPerSecondLeansNineteenAndAHalfRight() {
        XCTAssertEqual(try XCTUnwrap(lean(20, 80, 90)), 19.59, accuracy: 0.01)
    }

    func testGoldenTheTurnAcrossNorthIsTenDegreesNotThreeHundredAndForty() {
        XCTAssertEqual(try XCTUnwrap(lean(20, 355, 5)), 19.59, accuracy: 0.01)
    }

    func testGoldenALeftTurnLeansNegative() {
        XCTAssertEqual(try XCTUnwrap(lean(20, 90, 80)), -19.59, accuracy: 0.01)
    }

    func testGoldenBelowFiveMetresPerSecondThereIsNoEstimate() {
        XCTAssertNil(lean(4, 80, 90))
    }

    func testATurnSharperThanAStreetBikeCanLeanIsNoiseNotAnEstimate() {
        XCTAssertNil(lean(40, 0, 90))
        XCTAssertEqual(try XCTUnwrap(lean(20, 0, 39.5)), 54, accuracy: 1)
    }

    func testTheAlignedSeriesKeepsOnePlacePerPairOfFixesSoASlowStretchDoesNotShiftTheRest() {
        let aligned = Lean.aligned([
            fixAt(0, rideOrigin, speed: 20, bearing: 80),
            fixAt(1, east(rideOrigin, 20), speed: 2, bearing: 90),
            fixAt(2, east(rideOrigin, 22), speed: 2, bearing: 100),
            fixAt(3, east(rideOrigin, 42), speed: 20, bearing: 110),
        ])

        XCTAssertEqual(aligned.count, 3)
        XCTAssertNil(aligned[1])
        // The pair either side of the slow one averages 11 m/s turning 10 degrees a second.
        XCTAssertEqual(try XCTUnwrap(aligned[2]), 11.08, accuracy: 0.01)
    }

    func testTwoSpikesInARowDoNotMakeTheMaximum() {
        XCTAssertEqual(Lean.maxRight([10, 12, 50, 52, 11, 10, 12]), 12)
    }

    func testASeriesNeedsBothBearings() {
        XCTAssertEqual(Lean.series([
            fixAt(0, rideOrigin, speed: 20, bearing: 80),
            fixAt(1, east(rideOrigin, 20), speed: 20),
            fixAt(2, east(rideOrigin, 40), speed: 20, bearing: 90),
        ]), [])
    }

    func testMaximaPerSideComeFromTheMovingMedian() {
        let series: [Double] = [5, 20, 21, 40, 22, -10, -30, -31, -29]
        XCTAssertEqual(Lean.maxRight(series), 21)
        XCTAssertEqual(Lean.maxLeft(series), 29)
    }

    private func turning(_ degrees: [Double]) -> [Fix] {
        degrees.enumerated().map { fixAt($0, east(rideOrigin, Double($0) * 10), speed: 10, bearing: $1) }
    }

    private func ramp(_ start: Double, _ stepDegrees: Double, _ steps: Int) -> [Double] {
        (0...steps).map { start + Double($0) * stepDegrees }
    }

    func testAThirtyDegreeTurnAtThreeDegreesPerSecondIsACurve() {
        let stats = Curves.of(turning(ramp(0, 3, 10)))

        XCTAssertEqual(stats.left, 0)
        XCTAssertEqual(stats.right, 1)
        XCTAssertEqual(stats.curvinessDegreesPerKm, 300, accuracy: 0.01)
    }

    func testATwentyFiveDegreeTurnIsNotACurve() {
        XCTAssertEqual(Curves.of(turning(ramp(0, 5, 5))).right, 0)
    }

    func testALeftCurveIsCountedLeft() {
        XCTAssertEqual(Curves.of(turning(ramp(90, -4, 10))).left, 1)
    }

    func testNinetyDegreesOverOneKilometreIsNinetyDegreesPerKilometre() {
        let bearings = [Double](repeating: 0, count: 10) + ramp(3, 3, 29) + [Double](repeating: 90, count: 61)
        XCTAssertEqual(Curves.of(turning(bearings)).curvinessDegreesPerKm, 90, accuracy: 0.01)
    }
}
