// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import ChibbyCore

/// The reading is the one thing of this feature that outlives the process, so its shape is a
/// compatibility contract and not an implementation detail: there are phones with a stored reading
/// written by older versions.
final class WeatherInfoTests: XCTestCase {

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private func decode(_ text: String) throws -> WeatherInfo {
        try decoder.decode(WeatherInfo.self, from: Data(text.utf8))
    }

    private func encode(_ info: WeatherInfo) throws -> String {
        String(decoding: try encoder.encode(info), as: UTF8.self)
    }

    /// Exactly what the first version wrote: no `hourly`, and a `forecastSummary` that no longer
    /// exists. It has to load, and it has to load as a reading and not as a hole.
    func testAReadingStoredBeforeForecastSegmentsExistedStillLoads() throws {
        let stored = """
            {
              "locationName": "Barcelona",
              "temperature": 24,
              "temperatureUnit": "°C",
              "condition": "Clear",
              "type": "SUNNY",
              "forecastSummary": "",
              "timestamp": 1000000
            }
            """

        let restored = try decode(stored)

        XCTAssertEqual(restored.locationName, "Barcelona")
        XCTAssertEqual(restored.temperature, 24)
        XCTAssertEqual(restored.timestamp, 1_000_000)
        XCTAssertEqual(restored.hourly, [])
    }

    /// An entry as it sat on a test phone. It is shorter than the fixture above, and that is the
    /// point: a field holding its default is not written, so what is on disk carries neither
    /// `hourly` nor `temperatureUnit` nor `type`.
    func testTheReadingCachedOnATestPhoneDecodes() throws {
        let fromTheDevice =
            #"{"locationName":"Porto do Exemplo","temperature":21,"condition":"Clear","timestamp":1788291012328}"#

        let restored = try decode(fromTheDevice)

        XCTAssertEqual(restored.locationName, "Porto do Exemplo")
        XCTAssertEqual(restored.temperature, 21)
        XCTAssertEqual(restored.condition, "Clear")
        XCTAssertEqual(restored.timestamp, 1_788_291_012_328)
        XCTAssertEqual(restored.temperatureUnit, "°C")
        XCTAssertEqual(restored.type, .sunny)
        XCTAssertEqual(restored.hourly, [])
    }

    /// The other half of the same rule: what is written is as lean as what is read, so today's
    /// reading with no slots is stored exactly like the first version's.
    func testAFieldHoldingItsDefaultIsNotWrittenToDisk() throws {
        let reading = WeatherInfo(
            locationName: "Vigo",
            temperature: 14,
            condition: "Rain",
            type: .rain,
            timestamp: 1_000_000
        )

        let encoded = try encode(reading)

        XCTAssertFalse(encoded.contains("hourly"), "An empty forecast must not be written out")
        XCTAssertTrue(encoded.contains(#""condition":"Rain""#))
        XCTAssertFalse(encoded.contains("temperatureUnit"))
        XCTAssertFalse(encoded.contains("latitude"))
    }

    func testAReadingWithoutSegmentsIsStillAReading() {
        let reading = WeatherInfo(locationName: "Vigo", temperature: 14, condition: "Rain", type: .rain)

        XCTAssertTrue(reading.hourly.isEmpty)
    }

    func testSegmentsSurviveARoundTripThroughJson() throws {
        let reading = WeatherInfo(
            locationName: "Vigo",
            temperature: 14,
            condition: "Rain",
            type: .rain,
            hourly: [
                WeatherForecastSegment(timestamp: 1_010_000, temperature: 13, condition: "Overcast", type: .cloudy),
            ],
            timestamp: 1_000_000
        )

        XCTAssertEqual(try decode(try encode(reading)), reading)
    }

    /// What an older version wrote: an English caption in `condition` and no `caption` at all.
    /// `caption` comes back unknown and that is the accepted cost: the first fetch of a session
    /// replaces it within one round trip, and the icon is right the whole time because `type` is
    /// persisted too.
    func testAReadingWrittenBeforeTheCaptionExistedStillLoads() throws {
        let stored = """
            {
              "locationName": "Porto do Exemplo",
              "temperature": 21,
              "temperatureUnit": "°C",
              "condition": "Partly cloudy",
              "type": "SUN_AND_CLOUD",
              "timestamp": 1788291012328
            }
            """

        let restored = try decode(stored)

        XCTAssertEqual(restored.locationName, "Porto do Exemplo")
        XCTAssertEqual(restored.temperature, 21)
        XCTAssertEqual(restored.type, .sunAndCloud)
        XCTAssertEqual(restored.condition, "Partly cloudy")
        XCTAssertEqual(restored.caption, .unknown)
    }

    /// The same rule one level down: a stored slot is as old as the reading that carries it.
    func testASegmentWrittenBeforeTheCaptionExistedStillLoads() throws {
        let stored = """
            {
              "locationName": "Vigo",
              "temperature": 14,
              "condition": "Rain",
              "type": "RAIN",
              "hourly": [
                {"timestamp": 1010000, "temperature": 13, "condition": "Overcast", "type": "CLOUDY"}
              ],
              "timestamp": 1000000
            }
            """

        let restored = try decode(stored)

        XCTAssertEqual(restored.hourly.count, 1)
        XCTAssertEqual(restored.hourly.first?.condition, "Overcast")
        XCTAssertEqual(restored.hourly.first?.caption, .unknown)
        XCTAssertEqual(restored.hourly.first?.type, .cloudy)
    }

    func testTheCaptionSurvivesARoundTrip() throws {
        let reading = WeatherInfo(
            locationName: "Vigo",
            temperature: 14,
            caption: .rain,
            type: .rain,
            hourly: [WeatherForecastSegment(timestamp: 1_010_000, temperature: 13, caption: .overcast, type: .cloudy)],
            timestamp: 1_000_000
        )

        XCTAssertEqual(try decode(try encode(reading)), reading)
    }

    /// The compatibility field is read and never written, so a reading stored from here on carries
    /// no English at all: what is on disk stops being a sentence in one language.
    func testAReadingWrittenTodayCarriesNoEnglishCondition() throws {
        let reading = WeatherInfo(
            locationName: "Vigo",
            temperature: 14,
            caption: .rain,
            type: .rain,
            timestamp: 1_000_000
        )

        let encoded = try encode(reading)

        XCTAssertFalse(encoded.contains("condition"), "the English caption must not be written any more")
        XCTAssertTrue(encoded.contains(#""caption":"RAIN""#))
    }

    func testCoordinatesAndTheUnitSymbolSurviveARoundTrip() throws {
        let reading = WeatherInfo(
            locationName: "",
            temperature: 70,
            temperatureUnit: "°F",
            caption: .thunderstormWithHail,
            type: .storm,
            timestamp: 5,
            latitude: 40.42,
            longitude: -3.70
        )

        let encoded = try encode(reading)

        XCTAssertTrue(encoded.contains(#""caption":"THUNDERSTORM_WITH_HAIL""#))
        XCTAssertEqual(try decode(encoded), reading)
    }

    func testTheStoredSpellingOfEveryEnumIsTheUpperSnakeCaseName() {
        XCTAssertEqual(WeatherConditionType.sunAndCloud.rawValue, "SUN_AND_CLOUD")
        XCTAssertEqual(WmoCaption.freezingDrizzle.rawValue, "FREEZING_DRIZZLE")
        for type in WeatherConditionType.allCases { XCTAssertEqual(type.rawValue, type.rawValue.uppercased()) }
        for caption in WmoCaption.allCases { XCTAssertEqual(caption.rawValue, caption.rawValue.uppercased()) }
    }

    func testCorruptStoredDataDoesNotDecode() {
        XCTAssertThrowsError(try decode("not json"))
        XCTAssertThrowsError(try decode(#"{"locationName":"X","temperature":1,"type":"NOT_A_TYPE"}"#))
    }
}
