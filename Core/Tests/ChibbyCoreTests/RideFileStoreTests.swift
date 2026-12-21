// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideFileStoreTests: RideStoreTestCase {

    func testAClosedSegmentLeavesItsTrackItsDocumentAndTheRideSummary() async throws {
        let store = makeStore()
        let event = RideEvent.marker(
            RideEvent.Marker(timeMillis: rideT0 + 5_000, latitude: nil, longitude: nil, kind: .callIncoming)
        )
        store.open("s", name: "CB650R")
        store.append("s", ridingFixes(10))
        store.append("s", ridingFixes(10, fromSecond: 10, from: east(rideOrigin, 100)), events: [event])
        store.append("s", ridingFixes(10, fromSecond: 20, from: east(rideOrigin, 200)))
        store.close("s", atSecond: 30, reason: "DISCONNECT")
        await store.flush()

        XCTAssertEqual(store.rides.count, 1)
        let ride = try XCTUnwrap(store.rides.first)
        let track = try Data(contentsOf: file("\(ride.id)/s/track.bin"))
        XCTAssertEqual(track.count, TrackCodec.headerSize + 30 * TrackCodec.recordSize)
        let segment = try RideJson.decodeSegment(text("\(ride.id)/s/segment.json"))
        XCTAssertEqual(segment.closeKind, .sessionClosed)
        XCTAssertEqual(segment.closeReason, "DISCONNECT")
        XCTAssertEqual(try text("\(ride.id)/s/events.ndjson").split(separator: "\n").count, 1)
        XCTAssertEqual(try XCTUnwrap(ride.summary).distanceMeters, 290, accuracy: 0.5)
        XCTAssertEqual(ride.vehicleName, "CB650R")
        let loaded = await store.load(ride.id)
        XCTAssertEqual(loaded?.segments.first?.events, [event])
    }

    func testClosingASegmentWithFixesAnnouncesTheSavedRide() async throws {
        let store = makeStore()
        let saved = StreamLog(store.savedRides())
        store.ride("s", fromSecond: 0)
        store.open("empty", atSecond: 20)
        store.close("empty", atSecond: 21)
        await store.flush()

        await eventually { !saved.all.isEmpty }
        await settle()
        XCTAssertEqual(saved.all.map(\.id), store.rides.map(\.id))
        XCTAssertEqual(try XCTUnwrap(saved.all.first?.summary).distanceMeters, 90, accuracy: 0.5)
    }

    func testTheListIsPublishedAsItChanges() async {
        let store = makeStore()
        let updates = StreamLog(store.rideUpdates())
        store.ride("s", fromSecond: 0)
        await store.flush()

        await eventually { updates.all.last?.map(\.segmentIds) == [["s"]] }
    }

    func testTheRideSurvivesARestartOfTheStore() async throws {
        let first = makeStore()
        first.ride("s", fromSecond: 0)
        await first.flush()

        let second = makeStore()
        await second.flush()

        XCTAssertEqual(second.rides, first.rides)
        let counts = await second.fixCounts(try XCTUnwrap(second.rides.first).id)
        XCTAssertEqual(counts, [10])
    }

    func testASegmentWithoutFixesLeavesNothing() async {
        let store = makeStore()
        store.open("s")
        store.append("s", [], events: [
            .marker(RideEvent.Marker(timeMillis: rideT0, latitude: nil, longitude: nil, kind: .gnssDisabled)),
        ])
        store.close("s", atSecond: 60)
        await store.flush()

        XCTAssertEqual(store.rides, [])
        XCTAssertEqual(names(in: root), [])
    }

    func testAnAppendAfterTheCloseIsIgnored() async throws {
        let store = makeStore()
        store.open("s")
        store.append("s", ridingFixes(3))
        store.close("s", atSecond: 3)
        store.append("s", ridingFixes(3, fromSecond: 3))
        await store.flush()

        let counts = await store.fixCounts(try XCTUnwrap(store.rides.first).id)
        XCTAssertEqual(counts, [3])
    }

    func testTheStoreWritesOnlyUnderItsRootAndLeavesNoTemporaryFile() async throws {
        let store = makeStore()
        store.ride("s", fromSecond: 0)
        await store.flush()

        XCTAssertEqual(names(in: folder), ["rides"])
        let ride = try XCTUnwrap(store.rides.first)
        XCTAssertEqual(names(in: file(ride.id)), ["ride.json", "s"])
        XCTAssertEqual(names(in: file("\(ride.id)/s")), ["segment.json", "track.bin"])
    }

    func testLoadingARideThatDoesNotExistGivesNothing() async {
        let loaded = await makeStore().load("nowhere")
        XCTAssertNil(loaded)
    }

    func testAFailedWriteIsReportedAndTheNextCommandRuns() async throws {
        try Data().write(to: root)
        let failures = Locked<[String]>([])
        let store = makeStore { what, _ in failures.mutate { $0.append(what) } }
        store.ride("a", fromSecond: 0)
        await store.flush()
        XCTAssertFalse(failures.value.isEmpty)

        try FileManager.default.removeItem(at: root)
        store.ride("b", fromSecond: 60)
        await store.flush()
        XCTAssertEqual(store.rides.map(\.segmentIds), [["b"]])
    }
}
