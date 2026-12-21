// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideSamplingPolicyTests: XCTestCase {

    private func decide(
        _ mode: RideGnssMode,
        charging: Bool = false,
        battery: Int? = 40,
        motion: MotionState = .moving,
        stoppedFor: Int64 = 0
    ) -> SamplingDecision {
        SamplingPolicy.decide(SamplingInput(
            mode: mode,
            charging: charging,
            batteryPercent: battery,
            motion: motion,
            stoppedForMillis: stoppedFor
        ))
    }

    private func request(_ interval: Int64, distance: Double = 0) -> SamplingDecision {
        .request(GnssRequest(intervalMillis: interval, minDistanceMeters: distance, maxUpdateDelayMillis: 0))
    }

    func testGoldenChargingAlwaysAsksEverySecond() {
        XCTAssertEqual(decide(.balanced, charging: true, motion: .stopped, stoppedFor: 600_000), request(1_000))
    }

    func testGoldenBalancedStoppedForTenMinutesAsksEveryTenSeconds() {
        XCTAssertEqual(decide(.balanced, motion: .stopped, stoppedFor: 600_000), request(10_000))
    }

    func testGoldenLowBatteryTurnsPreciseIntoSaver() {
        XCTAssertEqual(decide(.precise, battery: 12), request(3_000, distance: 10))
    }

    func testGoldenCriticalBatteryClosesTheSegment() {
        XCTAssertEqual(decide(.saver, battery: 4), .closeLowBattery)
    }

    func testChargingWinsOverCriticalBattery() {
        XCTAssertEqual(decide(.saver, charging: true, battery: 4), request(1_000))
    }

    func testAnUnknownBatteryLevelLimitsNothing() {
        XCTAssertEqual(decide(.precise, battery: nil), request(1_000))
    }

    func testPreciseAsksEverySecondEvenStopped() {
        XCTAssertEqual(decide(.precise, motion: .stopped, stoppedFor: 600_000), request(1_000))
    }

    func testBalancedStoppedUnderThreeMinutesStillAsksEverySecond() {
        XCTAssertEqual(decide(.balanced, motion: .stopped, stoppedFor: 179_999), request(1_000))
    }

    func testSaverMovingAsksEveryThreeSecondsOrTenMetres() {
        XCTAssertEqual(decide(.saver), request(3_000, distance: 10))
    }

    func testSaverStoppedForThreeMinutesAsksEveryThirtySeconds() {
        XCTAssertEqual(decide(.saver, motion: .stopped, stoppedFor: 180_000), request(30_000))
    }
}
