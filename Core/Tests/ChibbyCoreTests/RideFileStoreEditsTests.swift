// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideFileStoreEditsTests: RideStoreTestCase {

    private let daySeconds = 86_400

    private func day(_ days: Int64) -> Int64 { rideT0 + days * 86_400_000 }

    func testOneYearRetentionDeletesTheRideOfThirteenMonthsAgoButNotTheFavourite() async throws {
        let store = makeStore()
        store.ride("old", fromSecond: 0, windowMinutes: 0)
        store.ride("oldFavourite", fromSecond: 1_000, windowMinutes: 0)
        store.ride("recent", fromSecond: 300 * daySeconds, windowMinutes: 0)
        await store.flush()
        let favourite = try XCTUnwrap(store.rides.first { $0.segmentIds == ["oldFavourite"] })
        store.submit(.setFavorite(rideId: favourite.id, favorite: true))

        store.submit(.applyRetention(.oneYear, nowMillis: day(395)))
        await store.flush()

        XCTAssertEqual(store.rides.map(\.segmentIds), [["recent"], ["oldFavourite"]])
    }

    func testForeverKeepsEverything() async {
        let store = makeStore()
        store.ride("old", fromSecond: 0)
        store.submit(.applyRetention(.forever, nowMillis: day(3_650)))
        await store.flush()

        XCTAssertEqual(store.rides.count, 1)
    }

    func testDeletingARideRemovesItsDirectory() async throws {
        let store = makeStore()
        store.ride("a", fromSecond: 0)
        await store.flush()
        let id = try XCTUnwrap(store.rides.first).id

        store.submit(.delete(rideId: id))
        await store.flush()

        XCTAssertEqual(store.rides, [])
        XCTAssertFalse(exists(id))
    }

    func testDeletingEverythingEmptiesTheRoot() async {
        let store = makeStore()
        store.ride("a", fromSecond: 0)
        store.ride("b", fromSecond: daySeconds)
        store.submit(.deleteAll)
        await store.flush()

        XCTAssertEqual(store.rides, [])
        XCTAssertEqual(names(in: root), [])
    }

    func testRenameNotesAndFavouriteAreKept() async throws {
        let store = makeStore()
        store.ride("a", fromSecond: 0)
        await store.flush()
        let id = try XCTUnwrap(store.rides.first).id

        store.submit(.rename(rideId: id, title: "Costa da Morte"))
        store.submit(.setNotes(rideId: id, notes: "Viento fuerte"))
        store.submit(.setFavorite(rideId: id, favorite: true))
        await store.flush()

        let restarted = makeStore()
        await restarted.flush()
        let ride = try XCTUnwrap(restarted.rides.first)
        XCTAssertEqual(ride.title, "Costa da Morte")
        XCTAssertEqual(ride.notes, "Viento fuerte")
        XCTAssertTrue(ride.favorite)

        restarted.submit(.rename(rideId: id, title: "  "))
        await restarted.flush()
        XCTAssertNil(try XCTUnwrap(restarted.rides.first).title)
    }

    func testASummaryFromAnOlderVersionIsRebuiltWhenTheStoreStarts() async throws {
        let store = makeStore()
        store.ride("a", fromSecond: 0)
        await store.flush()
        var stale = try XCTUnwrap(store.rides.first)
        stale.summary?.summaryVersion = 0
        stale.summary?.distanceMeters = 1
        try write(RideJson.encodeRide(stale), to: "\(stale.id)/ride.json")

        let restarted = makeStore()
        await restarted.flush()

        let summary = try XCTUnwrap(restarted.rides.first?.summary)
        XCTAssertEqual(summary.summaryVersion, RideSummarizer.version)
        XCTAssertEqual(summary.distanceMeters, 90, accuracy: 0.5)
    }
}
