// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideMarkersTests: XCTestCase {

    private func stream<Value: Sendable>(_ values: Value...) -> AsyncStream<Value> {
        AsyncStream { continuation in
            for value in values { continuation.yield(value) }
            continuation.finish()
        }
    }

    private func collect(_ markers: AsyncStream<MarkerKind>) async -> [MarkerKind] {
        var all: [MarkerKind] = []
        for await marker in markers { all.append(marker) }
        return all
    }

    func testARingingCallThenActiveIsIncomingAndAnswered() async {
        let markers = await collect(RideMarkers.of(calls: stream(.idle, .ringing, .active, .idle)))
        XCTAssertEqual(markers, [.callIncoming, .callAnswered])
    }

    func testAnActiveCallThatNeverRangIsOutgoing() async {
        let markers = await collect(RideMarkers.of(calls: stream(.idle, .active)))
        XCTAssertEqual(markers, [.callOutgoing])
    }

    func testGuidanceStartingAndEndingAreTwoMarkers() async {
        let markers = await collect(RideMarkers.of(navigating: stream(false, true, true, false)))
        XCTAssertEqual(markers, [.navStarted, .navEnded])
    }

    func testGuidanceAlreadyRunningCountsAsStarted() async {
        let markers = await collect(RideMarkers.of(navigating: stream(true)))
        XCTAssertEqual(markers, [.navStarted])
    }

    func testANewTrackIsAMarkerButTheOnePlayingAtTheStartIsNot() async {
        let playing = RideTrackIdentity(title: "Uno", artist: "A")
        let next = RideTrackIdentity(title: "Dos", artist: "A")
        let nothing = RideTrackIdentity(title: "", artist: "")

        let markers = await collect(RideMarkers.of(tracks: stream(playing, playing, next, nothing)))

        XCTAssertEqual(markers, [.musicTrackChanged])
    }

    func testEverySourceIsMerged() async {
        let markers = await collect(RideMarkers.of(calls: stream(.ringing), navigating: stream(true)))
        XCTAssertEqual(Set(markers), [.callIncoming, .navStarted])
    }

    func testWithoutSourcesThereAreNoMarkers() async {
        let markers = await collect(RideMarkers.of())
        XCTAssertEqual(markers, [])
    }
}
