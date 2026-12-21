// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideMergeRuleTests: XCTestCase {

    private let previous = PreviousSegment(rideId: "ride", vehicleId: "F8:55", endMillis: rideT0, endPosition: rideOrigin)

    private func joins(
        afterMinutes minutes: Int64,
        north: Double?,
        windowMinutes: Int64 = 15,
        vehicle: String = "F8:55",
        hasPrevious: Bool = true
    ) -> Bool {
        MergeRule.joins(
            previous: hasPrevious ? previous : nil,
            vehicleId: vehicle,
            startMillis: rideT0 + minutes * 60_000,
            mergeWindowMillis: windowMinutes * 60_000,
            firstFix: north.map { offset(rideOrigin, north: $0) }
        )
    }

    func testGoldenTwelveMinutesAndThreeHundredMetresIsTheSameRide() {
        XCTAssertTrue(joins(afterMinutes: 12, north: 300))
    }

    func testGoldenTwentyMinutesIsANewRide() {
        XCTAssertFalse(joins(afterMinutes: 20, north: 300))
    }

    func testGoldenFiveKilometresAwayIsANewRide() {
        XCTAssertFalse(joins(afterMinutes: 5, north: 5_000))
    }

    func testGoldenWithoutAFixItDecidesByTimeAlone() {
        XCTAssertTrue(joins(afterMinutes: 5, north: nil))
    }

    func testAnotherMotorcycleIsANewRide() {
        XCTAssertFalse(joins(afterMinutes: 1, north: 10, vehicle: "AA:BB"))
    }

    func testAZeroWindowNeverJoins() {
        XCTAssertFalse(joins(afterMinutes: 0, north: 10, windowMinutes: 0))
    }

    func testWithoutAPreviousSegmentItIsANewRide() {
        XCTAssertFalse(joins(afterMinutes: 1, north: 10, hasPrevious: false))
    }
}
