// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import ChibbyCore

final class WeatherUrlBuilderTests: XCTestCase {

    func testBuildsTheCurrentWeatherQueryForACoordinate() {
        let url = OpenMeteoUrlBuilder.currentWeather(latitude: 40.42, longitude: -3.70, unit: .celsius)

        XCTAssertEqual(
            url,
            "https://api.open-meteo.com/v1/forecast" +
                "?latitude=40.42&longitude=-3.70" +
                "&current=temperature_2m,weather_code" +
                "&hourly=temperature_2m,weather_code" +
                "&forecast_days=2" +
                "&timeformat=unixtime" +
                "&temperature_unit=celsius"
        )
    }

    /// The page speaks the hours ahead: the reading alone is exactly what is shown without
    /// entering, so a page that only repeated it would have nothing to say.
    func testTheRequestAsksForTheHourlyBlockAsWellAsTheCurrentOne() {
        let url = OpenMeteoUrlBuilder.currentWeather(latitude: 1.0, longitude: 2.0, unit: .celsius)

        XCTAssertTrue(url.contains("&current=temperature_2m,weather_code"))
        XCTAssertTrue(url.contains("&hourly=temperature_2m,weather_code"))
    }

    /// The only thing needed from a slot is how many hours away it is, and with epochs that is a
    /// subtraction.
    func testTheRequestAsksForUnixTimestampsSoNoTimeZoneHasToBeParsed() {
        let url = OpenMeteoUrlBuilder.currentWeather(latitude: 1.0, longitude: 2.0, unit: .celsius)

        XCTAssertTrue(url.contains("&timeformat=unixtime"))
        XCTAssertFalse(url.contains("timezone="))
    }

    /// At 23:00 the slot nine hours ahead falls on the next day, and with one day it would not exist.
    func testTheRequestAsksForTwoDaysSoNineHoursAheadAlwaysExists() {
        let url = OpenMeteoUrlBuilder.currentWeather(latitude: 1.0, longitude: 2.0, unit: .celsius)

        XCTAssertTrue(url.contains("&forecast_days=2"))
    }

    /// The coordinate leaves the phone, so it leaves rounded: two decimals is about 1.1 km.
    func testRoundsCoordinatesToTwoDecimalsBeforeLeavingThePhone() {
        let url = OpenMeteoUrlBuilder.currentWeather(latitude: 40.416775, longitude: -3.703790, unit: .celsius)

        XCTAssertTrue(url.contains("latitude=40.42&longitude=-3.70"))
        XCTAssertFalse(url.contains("40.416775"))
    }

    func testCarriesTheTemperatureUnitOfThePreference() {
        let celsius = OpenMeteoUrlBuilder.currentWeather(latitude: 1.0, longitude: 2.0, unit: .celsius)
        let fahrenheit = OpenMeteoUrlBuilder.currentWeather(latitude: 1.0, longitude: 2.0, unit: .fahrenheit)

        XCTAssertTrue(celsius.hasSuffix("&temperature_unit=celsius"))
        XCTAssertTrue(fahrenheit.hasSuffix("&temperature_unit=fahrenheit"))
    }

    /// A Spanish or German phone formats 40.42 as `40,42`, which the API answers 400 to. The number
    /// goes on a wire, so it is formatted for the wire and not for the rider.
    func testFormatsCoordinatesForTheWireAndNotForThePhoneLocale() {
        let url = OpenMeteoUrlBuilder.currentWeather(latitude: 40.42, longitude: -3.70, unit: .celsius)

        XCTAssertTrue(url.contains("latitude=40.42&longitude=-3.70"))
        XCTAssertFalse(url.contains("40,42"))
    }

    func testTheUrlForTheCentreOfAmsterdam() {
        XCTAssertEqual(
            OpenMeteoUrlBuilder.currentWeather(latitude: 52.37, longitude: 4.89, unit: .celsius),
            "https://api.open-meteo.com/v1/forecast?latitude=52.37&longitude=4.89" +
                "&current=temperature_2m,weather_code&hourly=temperature_2m,weather_code" +
                "&forecast_days=2&timeformat=unixtime&temperature_unit=celsius"
        )
    }

    /// Two decimals rounded half up on the shortest decimal text of the number, as a `%.2f` of the
    /// reference platform does it.
    func testTwoDecimalsRoundsHalfUpOnTheShortestDecimalText() {
        let cases: [(Double, String)] = [
            (0, "0.00"), (-0.0, "-0.00"), (1, "1.00"), (1.005, "1.01"), (2.675, "2.68"),
            (0.005, "0.01"), (0.004, "0.00"), (-0.001, "-0.00"), (9.995, "10.00"), (99.999, "100.00"),
            (-3.7, "-3.70"), (40.416775, "40.42"), (-3.70379, "-3.70"), (180, "180.00"),
            (0.00001, "0.00"), (123456789.126, "123456789.13"), (1e20, "100000000000000000000.00"),
            (52.37, "52.37"), (4.89, "4.89"),
        ]
        for (value, text) in cases {
            XCTAssertEqual(OpenMeteoUrlBuilder.twoDecimals(value), text, "\(value)")
        }
    }
}
