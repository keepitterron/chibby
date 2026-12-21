// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import ChibbyCore

/// An unset preference resolves to Fahrenheit for `"US"` and to Celsius for every other country.
final class WeatherTemperatureUnitTests: XCTestCase {

    func testDefaultsToFahrenheitInTheUnitedStates() {
        XCTAssertEqual(TemperatureUnit.resolve(chosen: nil, country: "US"), .fahrenheit)
    }

    func testDefaultsToCelsiusEverywhereElse() {
        for country in ["ES", "JP", "GB", "PT", ""] {
            XCTAssertEqual(TemperatureUnit.resolve(chosen: nil, country: country), .celsius, "country \(country)")
        }
    }

    func testReadsTheCountryCaseInsensitively() {
        XCTAssertEqual(TemperatureUnit.resolve(chosen: nil, country: "us"), .fahrenheit)
    }

    func testAnExplicitChoiceWinsOverTheCountryDefault() {
        XCTAssertEqual(TemperatureUnit.resolve(chosen: .celsius, country: "US"), .celsius)
        XCTAssertEqual(TemperatureUnit.resolve(chosen: .fahrenheit, country: "ES"), .fahrenheit)
    }

    func testSymbolsAndApiValues() {
        XCTAssertEqual(TemperatureUnit.celsius.symbol, "°C")
        XCTAssertEqual(TemperatureUnit.fahrenheit.symbol, "°F")
        XCTAssertEqual(TemperatureUnit.celsius.apiValue, "celsius")
        XCTAssertEqual(TemperatureUnit.fahrenheit.apiValue, "fahrenheit")
    }
}
