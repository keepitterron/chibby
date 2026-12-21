// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideFileStoreMergeTests: RideStoreTestCase {

    func testASessionSoonAfterAndNearbyJoinsThePreviousRide() async {
        let store = makeStore()
        store.ride("a", fromSecond: 0)
        store.ride("b", fromSecond: 600, at: east(rideOrigin, 200))
        await store.flush()

        XCTAssertEqual(store.rides.map(\.segmentIds), [["a", "b"]])
    }

    func testASessionAfterTheWindowStartsANewRide() async {
        let store = makeStore()
        store.ride("a", fromSecond: 0)
        store.ride("b", fromSecond: 1_200, at: east(rideOrigin, 200))
        await store.flush()

        XCTAssertEqual(store.rides.count, 2)
    }

    func testWithoutAFixForTwoMinutesItJoinsByTime() async {
        let store = makeStore()
        store.ride("a", fromSecond: 0)
        store.open("b", atSecond: 300)
        await store.flush()
        await clock.advance(by: .seconds(121))
        store.append("b", [fixAt(500, east(rideOrigin, 9_000))])
        store.close("b", atSecond: 501)
        await store.flush()

        XCTAssertEqual(store.rides.map(\.segmentIds), [["a", "b"]])
    }

    func testAFirstFixFarAwayWithinTwoMinutesStartsANewRide() async {
        let store = makeStore()
        store.ride("a", fromSecond: 0)
        store.ride("b", fromSecond: 300, at: east(rideOrigin, 9_000))
        await store.flush()

        XCTAssertEqual(store.rides.count, 2)
        XCTAssertEqual(clock.pendingTimerCount, 0)
    }

    func testJoiningARideWithThePreviousMovesItsSegments() async throws {
        let store = makeStore()
        store.ride("a", fromSecond: 0, windowMinutes: 0)
        store.ride("b", fromSecond: 60, at: east(rideOrigin, 200), windowMinutes: 0)
        await store.flush()

        store.submit(.joinWithPrevious(rideId: try XCTUnwrap(store.rides.first).id))
        await store.flush()

        XCTAssertEqual(store.rides.map(\.segmentIds), [["a", "b"]])
        let counts = await store.fixCounts(try XCTUnwrap(store.rides.first).id)
        XCTAssertEqual(counts, [10, 10])
    }

    func testSplittingASegmentMakesItARideOfItsOwn() async throws {
        let store = makeStore()
        store.ride("a", fromSecond: 0)
        store.ride("b", fromSecond: 60, at: east(rideOrigin, 200))
        await store.flush()

        store.submit(.splitSegment(rideId: try XCTUnwrap(store.rides.first).id, segmentId: "b"))
        await store.flush()

        XCTAssertEqual(store.rides.map(\.segmentIds), [["b"], ["a"]])
        XCTAssertEqual(try XCTUnwrap(store.rides.last?.summary).distanceMeters, 90, accuracy: 0.5)
    }
}
