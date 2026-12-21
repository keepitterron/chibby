// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideDistanceAndDurationsTests: XCTestCase {

    func testParkedJitterAddsNeitherDistanceNorSplits() {
        for total in [24.0, 23.0, 36.0] {
            let parked = (0...6).map { fixAt($0, east(rideOrigin, Double($0 % 2) * total / 6), speed: 0) }
            let withoutSpeed = parked.map { $0.with { $0.speedMps = nil } }

            XCTAssertEqual(Distance.meters(withoutSpeed), total, accuracy: 0.01)
            XCTAssertEqual(Distance.meters(parked), 0)
            XCTAssertEqual(Splits.of([parked]), [])
        }
    }

    func testCountsSlowManeuversMissingSpeedAndLargeGapsBetweenStops() {
        let start = fixAt(0, rideOrigin, speed: 0)
        let end = fixAt(8, east(rideOrigin, 4))
        let far = fixAt(60, east(rideOrigin, 200), speed: 0)

        XCTAssertEqual(Distance.meters([start, end]), 4, accuracy: 0.01)
        XCTAssertEqual(Distance.meters([start, end.with { $0.speedMps = 0.5 }]), 4, accuracy: 0.01)
        XCTAssertEqual(Distance.meters([start, far]), 200, accuracy: 0.01)
    }

    func testGoldenReferenceRideDistance() {
        XCTAssertEqual(Distance.meters(referenceRide), 2_640.266, accuracy: 0.01)
    }

    func testGoldenReferenceRideDurations() {
        XCTAssertEqual(Durations(of: referenceRide), Durations(totalMillis: 180_000, movingMillis: 180_000))
    }

    func testTwoSegmentsDoNotAddTheStraightLineBetweenThem() {
        let first = Array(referenceRide.prefix(2))
        let second = Array(referenceRide.dropFirst(2))
        let expected = Distance.meters(first) + Distance.meters(second)

        XCTAssertEqual(Distance.rideMeters([first, second]), expected, accuracy: 1e-9)
        XCTAssertEqual(expected, 1_639.512, accuracy: 0.01)
    }

    func testAFortyFiveSecondGapAtWalkingPaceIsNotMoving() {
        let durations = Durations(of: ridingFixes(11) + [fixAt(55, east(rideOrigin, 145))])
        XCTAssertEqual(durations, Durations(totalMillis: 55_000, movingMillis: 10_000))
    }

    func testASingleFixHasNoDuration() {
        XCTAssertEqual(Durations(of: [referenceRide[0]]), Durations(totalMillis: 0, movingMillis: 0))
    }
}
