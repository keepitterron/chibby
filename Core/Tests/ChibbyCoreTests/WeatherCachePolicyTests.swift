// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import ChibbyCore

final class WeatherCachePolicyTests: XCTestCase {

    private let base = Date(timeIntervalSince1970: 1_000_000)

    private func reading(ageSeconds: Double, latitude: Double? = nil, longitude: Double? = nil,
                         locationName: String = "Madrid") -> WeatherInfo {
        WeatherInfo(
            locationName: locationName,
            temperature: 20,
            timestamp: Int64((base.timeIntervalSince1970 - ageSeconds) * 1000),
            latitude: latitude,
            longitude: longitude
        )
    }

    func testAReadingIsFreshForTwoHours() {
        XCTAssertEqual(WeatherCachePolicy.timeToLive, 7200)
        XCTAssertTrue(WeatherCachePolicy.isFresh(reading(ageSeconds: 0), now: base))
        XCTAssertTrue(WeatherCachePolicy.isFresh(reading(ageSeconds: 7200), now: base))
        XCTAssertFalse(WeatherCachePolicy.isFresh(reading(ageSeconds: 7200.001), now: base))
    }

    /// A phone that picks up network time mid-ride can move the clock backwards; an age below zero
    /// is a clock jump, not a fresh reading, and it must not discard the reading.
    func testAReadingFromTheFutureIsNotDiscarded() {
        XCTAssertTrue(WeatherCachePolicy.isFresh(reading(ageSeconds: -3600), now: base))
    }

    func testThePositionOfAReadingIsItsCoordinatesWhateverItsAge() {
        let old = reading(ageSeconds: 86_400, latitude: 40.42, longitude: -3.70)

        XCTAssertEqual(
            WeatherCachePolicy.position(of: old),
            GeoPosition(latitude: 40.42, longitude: -3.70, locality: "Madrid")
        )
    }

    func testAReadingWithoutCoordinatesHasNoPosition() {
        XCTAssertNil(WeatherCachePolicy.position(of: reading(ageSeconds: 0)))
        XCTAssertNil(WeatherCachePolicy.position(of: reading(ageSeconds: 0, latitude: 1.0)))
    }

    func testAnEmptyPlaceNameIsNoPlaceName() {
        let position = WeatherCachePolicy.position(
            of: reading(ageSeconds: 0, latitude: 1.0, longitude: 2.0, locationName: "")
        )

        XCTAssertNil(position?.locality)
    }
}
