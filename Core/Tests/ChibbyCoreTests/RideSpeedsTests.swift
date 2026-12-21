// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideSpeedsTests: XCTestCase {

    func testGoldenRobustMaxIgnoresAnIsolatedSpike() {
        XCTAssertEqual(Speeds.robustMax([20, 21, 60, 22, 23]), 23)
    }

    func testGoldenReferenceRideAverage() {
        XCTAssertEqual(try XCTUnwrap(Speeds.average(meters: 2_640.266, millis: 180_000)), 14.668, accuracy: 0.001)
    }

    func testAnAverageOverNoTimeIsUnknown() {
        XCTAssertNil(Speeds.average(meters: 100, millis: 0))
    }

    func testRobustMaxOfFewerThanThreeIsTheLowest() {
        XCTAssertEqual(Speeds.robustMax([30, 20]), 20)
        XCTAssertNil(Speeds.robustMax([]))
    }

    func testUsesTheImpliedSpeedWhenTheDopplerIsMissing() {
        let speeds = Speeds.perFix([
            fixAt(0, rideOrigin),
            fixAt(1, east(rideOrigin, 20)),
            fixAt(2, east(rideOrigin, 40), speed: 18),
        ])

        XCTAssertEqual(speeds.count, 2)
        XCTAssertEqual(speeds[0], 20, accuracy: 1e-6)
        XCTAssertEqual(speeds[1], 18)
    }
}
