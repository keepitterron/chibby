// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideMotionDetectorTests: XCTestCase {

    private var detector = MotionDetector()

    override func setUp() {
        detector = MotionDetector()
    }

    @discardableResult
    private func feed(_ seconds: Int, speed: Double?, eastMeters: Double = 0) -> MotionState {
        detector.update(fixAt(seconds, east(rideOrigin, eastMeters), speed: speed))
    }

    func testStartsStopped() {
        XCTAssertEqual(feed(0, speed: 0), .stopped)
    }

    func testStartsMovingAtTwoAndAHalfMetresPerSecond() {
        XCTAssertEqual(feed(0, speed: 2.4), .stopped)
        XCTAssertEqual(feed(1, speed: 2.5), .moving)
    }

    func testNineSecondsBelowOneMetrePerSecondIsStillMoving() {
        feed(0, speed: 10)
        for second in 1...9 { feed(second, speed: 0.5) }

        XCTAssertEqual(feed(10, speed: 0.5), .moving)
    }

    func testTenSecondsBelowOneMetrePerSecondIsStopped() {
        feed(0, speed: 10)
        for second in 1...10 { feed(second, speed: 0.5) }

        XCTAssertEqual(feed(11, speed: 0.5), .stopped)
        XCTAssertEqual(detector.stoppedSinceMillis, rideT0 + 1_000)
    }

    func testASpeedBetweenTheThresholdsKeepsMovingAndResetsTheStopClock() {
        feed(0, speed: 10)
        for second in 1...8 { feed(second, speed: 0.5) }
        feed(9, speed: 1.5)
        for second in 10...18 { feed(second, speed: 0.5) }

        XCTAssertEqual(feed(19, speed: 0.5), .moving)
    }

    func testUsesTheImpliedSpeedWhenTheFixHasNoDoppler() {
        feed(0, speed: nil)
        XCTAssertEqual(feed(1, speed: nil, eastMeters: 20), .moving)
    }

    func testStoppedSinceIsTheFirstFixWhileItNeverMoved() {
        feed(0, speed: 0)
        feed(30, speed: 0)

        XCTAssertEqual(detector.stoppedSinceMillis, rideT0)
        XCTAssertEqual(detector.stoppedForMillis(now: rideT0 + 30_000), 30_000)
    }
}
