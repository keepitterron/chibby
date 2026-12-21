// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideFixFilterTests: XCTestCase {

    private let a = fixAt(0, rideOrigin)
    private let b = fixAt(1, east(rideOrigin, 5), accuracy: 40)
    private let c = fixAt(2, offset(rideOrigin, north: 2_000))
    private let d = fixAt(2, east(rideOrigin, 10))

    private func filter(after fixes: Fix...) -> FixFilter {
        var filter = FixFilter()
        for fix in fixes { _ = filter.accept(fix) }
        return filter
    }

    func testRejectsASpikeTheDopplerDeniesAndKeepsThePreviousAnchor() {
        var filter = filter(after: fixAt(0, rideOrigin, speed: 4.29, altitude: 100))
        let spike = fixAt(1, east(rideOrigin, 41.7), speed: 3.54, altitude: 129)

        XCTAssertEqual(filter.accept(spike), .rejectedJump)
        XCTAssertEqual(filter.accept(fixAt(2, east(rideOrigin, 8), speed: 4)), .accepted)
    }

    func testRejectsExcessiveSpeedWithoutDoppler() {
        var filter = filter(after: a)
        XCTAssertEqual(filter.accept(fixAt(1, east(rideOrigin, 90))), .rejectedJump)
    }

    func testAcceptsHighwaySpeedMissingDopplerAndTunnelGaps() {
        var filter = filter(after: a.with { $0.speedMps = 72 })
        XCTAssertEqual(filter.accept(fixAt(1, east(rideOrigin, 75), speed: 75)), .accepted)
        XCTAssertEqual(filter.accept(fixAt(2, east(rideOrigin, 120))), .accepted)
        XCTAssertEqual(filter.accept(fixAt(3, east(rideOrigin, 160), speed: 5)), .accepted)
        XCTAssertEqual(filter.accept(fixAt(63, east(rideOrigin, 1_960), speed: 5)), .accepted)
    }

    func testAcceptsTheFirstFix() {
        var filter = FixFilter()
        XCTAssertEqual(filter.accept(a), .accepted)
    }

    func testRejectsPoorAccuracy() {
        var filter = filter(after: a)
        XCTAssertEqual(filter.accept(b), .rejectedAccuracy)
    }

    func testRejectsTeleport() {
        var filter = filter(after: a, b)
        XCTAssertEqual(filter.accept(c), .rejectedJump)
    }

    func testAcceptsAfterRejection() {
        var filter = filter(after: a, b, c)
        XCTAssertEqual(filter.accept(d), .accepted)
    }

    func testRejectsNonIncreasingTime() {
        var filter = filter(after: a, b, c, d)
        XCTAssertEqual(filter.accept(d), .rejectedTime)
    }

    func testAFixWithoutAccuracyIsJudgedOnTimeAndJumpOnly() {
        var filter = filter(after: a)
        XCTAssertEqual(filter.accept(d.with { $0.horizontalAccuracyMeters = nil }), .accepted)
    }
}
