// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import ChibbyCore

final class WeatherResponseParserTests: XCTestCase {

    private func body(temperature: String, code: String, unit: String = "°C") -> String {
        """
        {
          "latitude": 40.42,
          "longitude": -3.7,
          "generationtime_ms": 0.0289,
          "utc_offset_seconds": 0,
          "timezone": "GMT",
          "timezone_abbreviation": "GMT",
          "elevation": 665.0,
          "current_units": {
            "time": "iso8601",
            "interval": "seconds",
            "temperature_2m": "\(unit)",
            "weather_code": "wmo code"
          },
          "current": {
            "time": "2026-09-01T10:00",
            "interval": 900,
            "temperature_2m": \(temperature),
            "weather_code": \(code)
          }
        }
        """
    }

    func testParsesACurrentWeatherResponseIntoAnObservation() {
        let observation = OpenMeteoResponseParser.parse(body(temperature: "21.6", code: "2"))

        XCTAssertEqual(
            observation,
            WeatherObservation(
                temperature: 22,
                unitSymbol: "°C",
                condition: WmoCondition(type: .sunAndCloud, caption: .partlyCloudy)
            )
        )
    }

    /// `WeatherInfo.temperature` is an Int because the page has no room for decimals.
    func testRoundsTheTemperatureToAWholeDegree() {
        XCTAssertEqual(OpenMeteoResponseParser.parse(body(temperature: "21.6", code: "0"))?.temperature, 22)
        XCTAssertEqual(OpenMeteoResponseParser.parse(body(temperature: "21.4", code: "0"))?.temperature, 21)
        XCTAssertEqual(OpenMeteoResponseParser.parse(body(temperature: "-0.4", code: "0"))?.temperature, 0)
        XCTAssertEqual(OpenMeteoResponseParser.parse(body(temperature: "-2.6", code: "0"))?.temperature, -3)
        XCTAssertEqual(OpenMeteoResponseParser.parse(body(temperature: "18", code: "0"))?.temperature, 18)
    }

    /// Halves round up, also below zero: -2.5 is -2, as on the reference platform.
    func testHalvesRoundTowardsPositiveInfinity() {
        XCTAssertEqual(OpenMeteoResponseParser.parse(body(temperature: "2.5", code: "0"))?.temperature, 3)
        XCTAssertEqual(OpenMeteoResponseParser.parse(body(temperature: "-2.5", code: "0"))?.temperature, -2)
        XCTAssertEqual(OpenMeteoResponseParser.parse(body(temperature: "-0.5", code: "0"))?.temperature, 0)
    }

    /// The response says which scale it answered in, so the page never has to assume the request
    /// was honoured.
    func testReadsTheUnitSymbolFromTheResponseInsteadOfAssumingIt() {
        XCTAssertEqual(OpenMeteoResponseParser.parse(body(temperature: "70.2", code: "0", unit: "°F"))?.unitSymbol, "°F")
    }

    func testMapsTheWeatherCodeThroughTheWmoTable() {
        XCTAssertEqual(
            OpenMeteoResponseParser.parse(body(temperature: "14.0", code: "95"))?.condition,
            WmoCondition(type: .storm, caption: .thunderstorm)
        )
        XCTAssertEqual(
            OpenMeteoResponseParser.parse(body(temperature: "14.0", code: "123"))?.condition,
            WmoCondition(type: .unknown, caption: .unknown)
        )
    }

    func testRejectsMalformedJsonInsteadOfThrowing() {
        XCTAssertNil(OpenMeteoResponseParser.parse(""))
        XCTAssertNil(OpenMeteoResponseParser.parse("not json at all"))
        XCTAssertNil(OpenMeteoResponseParser.parse(#"{"current": "#))
    }

    func testRejectsAResponseWithoutAUsableCurrentBlock() {
        XCTAssertNil(OpenMeteoResponseParser.parse(#"{"error": true, "reason": "Invalid latitude"}"#))
        XCTAssertNil(OpenMeteoResponseParser.parse(#"{"current": {"time": "2026-09-01T10:00"}}"#))
        XCTAssertNil(
            OpenMeteoResponseParser.parse(
                #"{"current": {"temperature_2m": 21.6}, "current_units": {"temperature_2m": "°C"}}"#
            )
        )
    }

    /// A response that answers the reading but not the units is still usable: the scale defaults to
    /// the degree sign alone rather than throwing the whole reading away.
    func testFallsBackToABareDegreeSignWhenTheUnitsBlockIsMissing() {
        let observation = OpenMeteoResponseParser.parse(
            #"{"current": {"temperature_2m": 21.6, "weather_code": 0}}"#
        )

        XCTAssertEqual(observation?.temperature, 22)
        XCTAssertEqual(observation?.unitSymbol, "°")
    }

    // MARK: Odd fields

    /// A quoted number reads as the number it spells, and a whole-number weather code must be
    /// written without a fraction.
    func testToleratesQuotedNumbersAndRejectsAFractionalCode() {
        XCTAssertEqual(
            OpenMeteoResponseParser.parse(#"{"current": {"temperature_2m": "21.6", "weather_code": "2"}}"#)?.temperature,
            22
        )
        XCTAssertNil(OpenMeteoResponseParser.parse(#"{"current": {"temperature_2m": 21.6, "weather_code": 2.0}}"#))
    }

    func testRejectsNullAndStructuredFieldsWhereANumberBelongs() {
        XCTAssertNil(OpenMeteoResponseParser.parse(#"{"current": {"temperature_2m": null, "weather_code": 0}}"#))
        XCTAssertNil(OpenMeteoResponseParser.parse(#"{"current": {"temperature_2m": [1], "weather_code": 0}}"#))
        XCTAssertNil(OpenMeteoResponseParser.parse(#"{"current": {"temperature_2m": 1, "weather_code": {}}}"#))
        XCTAssertNil(OpenMeteoResponseParser.parse(#"{"current": null}"#))
        XCTAssertNil(OpenMeteoResponseParser.parse(#"{"current": []}"#))
        XCTAssertNil(OpenMeteoResponseParser.parse("[1, 2]"))
        XCTAssertNil(OpenMeteoResponseParser.parse("42"))
    }

    /// A units block that is present but not an object spoils the reading; one that is absent does not.
    func testAUnitsBlockOfTheWrongShapeSpoilsTheReading() {
        XCTAssertNil(
            OpenMeteoResponseParser.parse(
                #"{"current_units": null, "current": {"temperature_2m": 1, "weather_code": 0}}"#
            )
        )
        XCTAssertNil(
            OpenMeteoResponseParser.parse(
                #"{"current_units": {"temperature_2m": []}, "current": {"temperature_2m": 1, "weather_code": 0}}"#
            )
        )
    }

    func testTrailingGarbageIsNotAResponse() {
        XCTAssertNil(OpenMeteoResponseParser.parse(#"{"current": {"temperature_2m": 1, "weather_code": 0}} x"#))
    }

    func testHugeAndNotANumberTemperatures() {
        XCTAssertEqual(
            OpenMeteoResponseParser.parse(#"{"current": {"temperature_2m": 1e30, "weather_code": 0}}"#)?.temperature,
            Int(Int32.max)
        )
        XCTAssertNil(OpenMeteoResponseParser.parse(#"{"current": {"temperature_2m": "NaN", "weather_code": 0}}"#))
    }

    // MARK: The hourly block

    /// The shape the request asks for: `timeformat=unixtime`, so the three arrays are epochs,
    /// degrees and WMO codes, index by index.
    private func bodyWithHourly(
        times: String = "[1756684800, 1756688400, 1756692000]",
        temperatures: String = "[18.2, 17.6, 16.4]",
        codes: String = "[0, 2, 61]"
    ) -> String {
        """
        {
          "current_units": { "temperature_2m": "°C", "weather_code": "wmo code" },
          "current": { "temperature_2m": 21.6, "weather_code": 2 },
          "hourly_units": { "time": "unixtime", "temperature_2m": "°C" },
          "hourly": {
            "time": \(times),
            "temperature_2m": \(temperatures),
            "weather_code": \(codes)
          }
        }
        """
    }

    func testReadsTheHourlyBlockIntoSamples() {
        let samples = OpenMeteoResponseParser.parseHourly(bodyWithHourly())

        XCTAssertEqual(samples.count, 3)
        XCTAssertEqual(samples[0].epochSeconds, 1756684800)
        XCTAssertEqual(samples[0].temperature, 18)
        XCTAssertEqual(samples[2].epochSeconds, 1756692000)
        XCTAssertEqual(samples[2].temperature, 16)
    }

    /// The same table the current reading goes through, so a slot and a reading never disagree.
    func testHourlySamplesCarryTheirWmoCondition() {
        let samples = OpenMeteoResponseParser.parseHourly(bodyWithHourly())

        XCTAssertEqual(samples[0].condition, WmoCondition(type: .sunny, caption: .clear))
        XCTAssertEqual(samples[1].condition, WmoCondition(type: .sunAndCloud, caption: .partlyCloudy))
        XCTAssertEqual(samples[2].condition, WmoCondition(type: .rain, caption: .rain))
    }

    /// A response with only `current`: a reading with no hours ahead is still a reading.
    func testAResponseWithNoHourlyBlockGivesNoSamples() {
        XCTAssertEqual(OpenMeteoResponseParser.parseHourly(body(temperature: "21.6", code: "2")), [])
    }

    func testMalformedJsonGivesNoSamplesInsteadOfThrowing() {
        XCTAssertEqual(OpenMeteoResponseParser.parseHourly(""), [])
        XCTAssertEqual(OpenMeteoResponseParser.parseHourly("not json at all"), [])
        XCTAssertEqual(OpenMeteoResponseParser.parseHourly(#"{"hourly": "#), [])
    }

    /// Three arrays read index by index is the one way this parser could fail, and it must not: a
    /// short array is a truncated forecast, not a lost reading.
    func testMismatchedHourlyArraysAreTruncatedToTheShortest() {
        let samples = OpenMeteoResponseParser.parseHourly(
            bodyWithHourly(
                times: "[1756684800, 1756688400, 1756692000]",
                temperatures: "[18.2, 17.6]",
                codes: "[0, 2, 61]"
            )
        )

        XCTAssertEqual(samples.count, 2)
        XCTAssertEqual(samples[1].epochSeconds, 1756688400)
    }

    /// The API answers `null` for a slot it has no value for. One hole is one slot lost, not the
    /// whole forecast, and the slots around it keep their own timestamps.
    func testASlotWithANullTemperatureIsSkippedAndTheRestSurvive() {
        let samples = OpenMeteoResponseParser.parseHourly(bodyWithHourly(temperatures: "[18.2, null, 16.4]"))

        XCTAssertEqual(samples.count, 2)
        XCTAssertEqual(samples[0].epochSeconds, 1756684800)
        XCTAssertEqual(samples[1].epochSeconds, 1756692000)
        XCTAssertEqual(samples[1].temperature, 16)
    }

    /// A slot that is itself an object or an array is structurally broken: it costs the block.
    func testAStructurallyBrokenSlotCostsTheWholeBlock() {
        XCTAssertEqual(OpenMeteoResponseParser.parseHourly(bodyWithHourly(temperatures: "[18.2, [1], 16.4]")), [])
        XCTAssertEqual(OpenMeteoResponseParser.parseHourly(bodyWithHourly(times: "{}")), [])
    }

    /// Two entries into the same body, and neither may spoil the other.
    func testTheCurrentBlockStillParsesWhenTheHourlyBlockIsPresent() {
        let observation = OpenMeteoResponseParser.parse(bodyWithHourly())

        XCTAssertEqual(observation?.temperature, 22)
        XCTAssertEqual(observation?.condition, WmoCondition(type: .sunAndCloud, caption: .partlyCloudy))
    }
}
