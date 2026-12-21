// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideGeoMathTests: XCTestCase {

    func testHaversineMatchesTheThreeLegsOfTheReferenceRide() {
        let corners = referenceRide.map(\.position)
        XCTAssertEqual(GeoMath.haversineMeters(corners[0], corners[1]), 819.815, accuracy: 0.01)
        XCTAssertEqual(GeoMath.haversineMeters(corners[1], corners[2]), 1_000.754, accuracy: 0.01)
        XCTAssertEqual(GeoMath.haversineMeters(corners[2], corners[3]), 819.697, accuracy: 0.01)
    }

    func testSameCoordinatesAreZeroMetresApart() {
        let madrid = LatLon(latitude: 40.4168, longitude: -3.7038)
        XCTAssertEqual(GeoMath.haversineMeters(madrid, madrid), 0, accuracy: 0.001)
    }

    func testMadridToToledoIsAboutSixtySevenKilometres() {
        let distance = GeoMath.haversineMeters(
            LatLon(latitude: 40.4168, longitude: -3.7038),
            LatLon(latitude: 39.8581, longitude: -4.0226)
        )
        XCTAssertEqual(distance, 67_500, accuracy: 1_000)
    }

    func testAngularDeltaWrapsAroundNorth() {
        XCTAssertEqual(GeoMath.angularDelta(from: 355, to: 5), 10, accuracy: 1e-9)
        XCTAssertEqual(GeoMath.angularDelta(from: 5, to: 355), -10, accuracy: 1e-9)
        XCTAssertEqual(GeoMath.angularDelta(from: 90, to: 80), -10, accuracy: 1e-9)
    }

    func testAngularDeltaOfHalfATurnIsPositive() {
        XCTAssertEqual(GeoMath.angularDelta(from: 0, to: 180), 180, accuracy: 1e-9)
        XCTAssertEqual(GeoMath.angularDelta(from: 180, to: 0), 180, accuracy: 1e-9)
    }

    func testRoundingSendsHalvesUpAndSaturates() {
        XCTAssertEqual([2.5, -2.5, -2.6, 0.49999999999999994].map(RideRounding.int64), [3, -2, -3, 0])
        XCTAssertEqual([.infinity, -.infinity, .nan].map(RideRounding.int64), [.max, .min, 0])
        XCTAssertEqual(RideRounding.int32(1e12), .max)
    }
}
