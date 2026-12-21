// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideWeatherTests: XCTestCase {

    private func reading(_ minute: Int64, _ celsius: Double, _ type: WeatherConditionType, _ place: String?) -> RideEvent {
        .weather(RideEvent.Weather(
            timeMillis: rideT0 + minute * 60_000,
            latitude: nil,
            longitude: nil,
            celsius: celsius,
            condition: type,
            caption: .unknown,
            place: place
        ))
    }

    private func marker(_ kind: MarkerKind) -> RideEvent {
        .marker(RideEvent.Marker(timeMillis: rideT0 + 1, latitude: nil, longitude: nil, kind: kind))
    }

    func testSummarizesTheReadingsOfTheRide() {
        let weather = RideWeather(events: [
            reading(0, 18, .cloudy, "Fisterra"),
            marker(.callIncoming),
            reading(15, 22, .sunny, "Vilanova"),
            reading(30, 20, .sunny, "Cambados"),
        ])

        XCTAssertEqual(weather, RideWeather(
            startCelsius: 18,
            minCelsius: 18,
            maxCelsius: 22,
            mostFrequent: .sunny,
            startPlace: "Fisterra",
            endPlace: "Cambados"
        ))
    }

    func testWithoutReadingsThereIsNoWeather() {
        XCTAssertNil(RideWeather(events: [marker(.linkLost)]))
    }

    func testTheSummaryCarriesTheWeatherOfItsEvents() {
        let summary = RideSummarizer.summarize([referenceRide], events: [reading(0, 18, .clear, "A Illa")])
        XCTAssertEqual(summary?.weather?.startPlace, "A Illa")
    }
}
