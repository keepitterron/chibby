// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideSummarizerTests: XCTestCase {

    func testTheVersionIsNewerThanEveryChangeOfAMetric() {
        XCTAssertGreaterThanOrEqual(RideSummarizer.version, 5)
    }

    func testGoldenReferenceRideSummary() throws {
        let summary = try XCTUnwrap(RideSummarizer.summarize([referenceRide]))

        XCTAssertEqual(summary.summaryVersion, RideSummarizer.version)
        XCTAssertEqual(summary.startMillis, rideT0)
        XCTAssertEqual(summary.endMillis, rideT0 + 180_000)
        XCTAssertEqual(summary.distanceMeters, 2_640.266, accuracy: 0.01)
        XCTAssertEqual(summary.durationMillis, 180_000)
        XCTAssertEqual(summary.movingMillis, 180_000)
        XCTAssertEqual(try XCTUnwrap(summary.averageMovingSpeedMps), 14.668, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(summary.averageSpeedMps), 14.668, accuracy: 0.001)
        XCTAssertEqual(summary.splits.count, 3)
    }

    func testThePreviewDrawsTheRideFromStartToEnd() throws {
        let summary = try XCTUnwrap(RideSummarizer.summarize([referenceRide]))
        let preview = RoutePreview.decode(summary.preview)

        XCTAssertEqual(try XCTUnwrap(preview.first).latitude, 42.5, accuracy: 1e-5)
        XCTAssertEqual(try XCTUnwrap(preview.last).longitude, -8.8, accuracy: 1e-5)
    }

    func testTwoSegmentsAreOneRideWithTheIgnitionOffBetweenThem() throws {
        let first = Array(referenceRide.prefix(2))
        let second = referenceRide.dropFirst(2).map { $0.with { $0.timeMillis += 600_000 } }

        let summary = try XCTUnwrap(RideSummarizer.summarize([first, second]))

        XCTAssertEqual(summary.distanceMeters, 1_639.512, accuracy: 0.01)
        XCTAssertEqual(summary.durationMillis, 120_000)
        XCTAssertEqual(summary.endMillis, rideT0 + 780_000)
        XCTAssertEqual(summary.stops.map(\.kind), [.ignitionOff])
        XCTAssertEqual(summary.stops.map(\.durationMillis), [660_000])
    }

    func testARideWithoutFixesHasNoSummary() {
        XCTAssertNil(RideSummarizer.summarize([[], []]))
    }
}
