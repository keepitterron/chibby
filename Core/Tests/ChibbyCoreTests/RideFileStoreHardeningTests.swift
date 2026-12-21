// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

/// What the store does when a command meets a segment still recording, or a file it cannot read.
final class RideFileStoreHardeningTests: RideStoreTestCase {

    /// A closed ride "a" that the segment "b", still recording, has joined.
    private func storeRecordingB() async throws -> (store: FileRideStore, rideId: String) {
        let store = makeStore()
        store.ride("a", fromSecond: 0)
        store.open("b", atSecond: 60)
        store.append("b", ridingFixes(10, fromSecond: 60))
        await store.flush()
        return (store, try XCTUnwrap(store.rides.first).id)
    }

    private func finishB(_ store: FileRideStore) async {
        store.append("b", ridingFixes(10, fromSecond: 70, from: east(rideOrigin, 100)))
        store.close("b", atSecond: 80)
        await store.flush()
    }

    func testSplittingOffTheSegmentBeingRecordedKeepsEveryFixOfIt() async throws {
        let (store, rideId) = try await storeRecordingB()

        store.submit(.splitSegment(rideId: rideId, segmentId: "b"))
        await finishB(store)

        let split = try XCTUnwrap(store.rides.first { $0.segmentIds == ["b"] })
        let counts = await store.fixCounts(split.id)
        XCTAssertEqual(counts, [20])
        XCTAssertNotNil(split.summary)
    }

    func testDeletingTheRideBeingRecordedRemovesWhatWasRiddenAndKeepsRecordingANewOne() async throws {
        let (store, rideId) = try await storeRecordingB()

        store.submit(.delete(rideId: rideId))
        await finishB(store)

        XCTAssertEqual(store.rides.map(\.segmentIds), [["b"]])
        let counts = await store.fixCounts(try XCTUnwrap(store.rides.first).id)
        XCTAssertEqual(counts, [20])
    }

    func testRetentionNeverDeletesTheRideBeingRecorded() async throws {
        let (store, _) = try await storeRecordingB()

        store.submit(.applyRetention(.oneYear, nowMillis: rideT0 + 1_000 * 86_400_000))
        await finishB(store)

        XCTAssertEqual(store.rides.map(\.segmentIds), [["a", "b"]])
    }

    func testJoiningKeepsTheSegmentsInTimeOrder() async throws {
        let store = makeStore()
        store.ride("a", fromSecond: 0)
        store.ride("b", fromSecond: 60)
        store.ride("c", fromSecond: 120)
        await store.flush()
        store.submit(.splitSegment(rideId: try XCTUnwrap(store.rides.first).id, segmentId: "b"))
        await store.flush()

        let split = try XCTUnwrap(store.rides.first { $0.segmentIds == ["b"] })
        store.submit(.joinWithPrevious(rideId: split.id))
        await store.flush()

        XCTAssertEqual(store.rides.map(\.segmentIds), [["a", "b", "c"]])
    }

    func testAnUnreadableRideFileDoesNotStopTheOthersOrNewRides() async throws {
        try FileManager.default.createDirectory(at: file("broken"), withIntermediateDirectories: true)
        try write("", to: "broken/ride.json")
        let store = makeStore()
        store.ride("a", fromSecond: 0, windowMinutes: 0)
        await store.flush()

        XCTAssertEqual(store.rides.map(\.segmentIds), [["a"]])
    }

    func testATrackTooShortForItsHeaderDoesNotStopTheRecoveryOfOtherRides() async throws {
        let first = makeStore()
        first.open("s", windowMinutes: 0)
        first.append("s", ridingFixes(10))
        await first.flush()
        let good = try XCTUnwrap(names(in: root).first)
        try FileManager.default.createDirectory(at: file("broken/t"), withIntermediateDirectories: true)
        try write(RideJson.encodeRide(RideDocument(id: "broken", segmentIds: ["t"])), to: "broken/ride.json")
        try Data(count: 5).write(to: file("broken/t/track.bin"))

        let recovered = makeStore()
        await recovered.flush()

        XCTAssertEqual(recovered.rides.map(\.id), [good])
        XCTAssertNotNil(recovered.rides.first?.summary)
    }

    func testARideLeftWithoutASummaryGetsOneOnTheNextStart() async throws {
        let first = makeStore()
        first.ride("a", fromSecond: 0, windowMinutes: 0)
        await first.flush()
        var ride = try XCTUnwrap(first.rides.first)
        ride.summary = nil
        try write(RideJson.encodeRide(ride), to: "\(ride.id)/ride.json")

        let restarted = makeStore()
        await restarted.flush()

        XCTAssertNotNil(restarted.rides.first?.summary)
    }
}
