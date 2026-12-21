// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideStopsTests: XCTestCase {

    private func standing(from second: Int, for seconds: Int, at place: LatLon = rideOrigin) -> [Fix] {
        (second...second + seconds).map { fixAt($0, east(place, Double($0 % 4) * 5), speed: 0) }
    }

    func testGoldenOneHundredFiftySecondsStandingIsAStop() {
        let stops = Stops.detect(standing(from: 0, for: 150))

        XCTAssertEqual(stops.map(\.kind), [.stopped])
        XCTAssertEqual(stops.map(\.startMillis), [rideT0])
        XCTAssertEqual(stops.map(\.durationMillis), [150_000])
    }

    func testGoldenOneHundredSecondsStandingIsNotAStop() {
        XCTAssertEqual(Stops.detect(standing(from: 0, for: 100)), [])
    }

    func testAStopThatLeavesFiftyMetresIsSplit() {
        let fixes = standing(from: 0, for: 129) + standing(from: 130, for: 129, at: east(rideOrigin, 100))
        XCTAssertEqual(Stops.detect(fixes).map(\.startMillis), [rideT0, rideT0 + 130_000])
    }

    func testRidingIsNoStop() {
        XCTAssertEqual(Stops.detect(ridingFixes(301)), [])
    }

    func testTheTimeBetweenSegmentsIsAnIgnitionOffStop() {
        let first = [fixAt(0, rideOrigin), fixAt(60, east(rideOrigin, 500))]
        let second = [fixAt(780, east(rideOrigin, 520)), fixAt(840, east(rideOrigin, 1_000))]

        let stops = Stops.betweenSegments([first, second])

        XCTAssertEqual(stops.map(\.kind), [.ignitionOff])
        XCTAssertEqual(stops.map(\.startMillis), [rideT0 + 60_000])
        XCTAssertEqual(stops.map(\.durationMillis), [720_000])
    }
}
