// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideFileStoreRecoveryTests: RideStoreTestCase {

    /// A store that dies after writing fixes: no close ever reaches it.
    private func dieWhileRecording(fixes: Int) async throws -> String {
        let store = makeStore()
        store.open("s", windowMinutes: 0)
        store.append("s", ridingFixes(fixes))
        await store.flush()
        return try XCTUnwrap(names(in: root).first)
    }

    func testASegmentWithoutItsDocumentIsClosedAsTruncatedAtItsLastFix() async throws {
        let rideId = try await dieWhileRecording(fixes: 20)

        let recovered = makeStore()
        let loaded = await recovered.load(rideId)

        let segment = try XCTUnwrap(loaded?.segments.first?.document)
        XCTAssertEqual(segment.closeKind, .truncated)
        XCTAssertEqual(segment.endMillis, rideT0 + 19_000)
        XCTAssertNotNil(segment.endLatitude)
        XCTAssertNotNil(segment.endLongitude)
        XCTAssertEqual(try XCTUnwrap(recovered.rides.first?.summary).distanceMeters, 190, accuracy: 0.5)
    }

    func testAHalfWrittenRecordIsCutOffTheTrack() async throws {
        let track = file("\(try await dieWhileRecording(fixes: 3))/s/track.bin")
        try (Data(contentsOf: track) + Data(count: 7)).write(to: track)

        await makeStore().flush()

        XCTAssertEqual(try Data(contentsOf: track).count, TrackCodec.headerSize + 3 * TrackCodec.recordSize)
    }

    func testATruncatedSegmentWithoutFixesIsDropped() async throws {
        let track = file("\(try await dieWhileRecording(fixes: 1))/s/track.bin")
        try Data(contentsOf: track).prefix(TrackCodec.headerSize).write(to: track)

        let recovered = makeStore()
        await recovered.flush()

        XCTAssertEqual(recovered.rides, [])
        XCTAssertEqual(names(in: root), [])
    }

    func testRecoveryRunsBeforeTheNextSegmentOpens() async throws {
        let rideId = try await dieWhileRecording(fixes: 5)

        let next = makeStore()
        next.open("t", atSecond: 60, windowMinutes: 0)
        next.append("t", [fixAt(60, rideOrigin)])
        await next.flush()

        XCTAssertTrue(exists("\(rideId)/s/segment.json"))
    }

    func testAnUnreadableTrackMarksTheRideUnsupportedAndKeepsIt() async throws {
        let track = file("\(try await dieWhileRecording(fixes: 5))/s/track.bin")
        var bytes = try Data(contentsOf: track)
        bytes[4] = 9
        try bytes.write(to: track)

        let recovered = makeStore()
        await recovered.flush()

        XCTAssertEqual(recovered.rides.map(\.unsupported), [true])
        XCTAssertEqual(try Data(contentsOf: track), bytes)
        let loaded = await recovered.load(try XCTUnwrap(recovered.rides.first).id)
        XCTAssertEqual(loaded?.segments.map(\.readable), [false])
    }
}
