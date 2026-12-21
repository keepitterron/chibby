// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import ChibbyCore

final class WeatherJSONTests: XCTestCase {

    func testKeepsNumbersAsTheyWereWritten() throws {
        guard case .array(let items)? = WeatherJSON.parse("[2, 2.0, -0, 1e5, 0.5E-3]") else {
            return XCTFail("not an array")
        }
        XCTAssertEqual(try items.map { try $0.primitiveContent }, ["2", "2.0", "-0", "1e5", "0.5E-3"])
    }

    func testParsesStringsWithEscapes() throws {
        guard case .string(let text)? = WeatherJSON.parse(#""a\"b\\c\/d\n\u00e9\ud83d\ude00""#) else {
            return XCTFail("not a string")
        }
        XCTAssertEqual(text, "a\"b\\c/d\né😀")
    }

    func testReadsNullAsItsFourLettersAndRejectsStructuresAsPrimitives() throws {
        XCTAssertEqual(try WeatherJSON.null.primitiveContent, "null")
        XCTAssertEqual(try WeatherJSON.bool(true).primitiveContent, "true")
        XCTAssertThrowsError(try WeatherJSON.array([]).primitiveContent)
        XCTAssertThrowsError(try WeatherJSON.object([:]).primitiveContent)
    }

    func testRejectsWhatIsNotStrictJson() {
        for text in ["", " ", "{", "[1,]", "{\"a\":1,}", "01", "1.", ".5", "+1", "NaN", "'a'", "[1] 2",
                     "{\"a\" 1}", "\"\\x\"", "\"\u{01}\"", "tru", "nul", "\"\\ud800\""] {
            XCTAssertNil(WeatherJSON.parse(text), text)
        }
    }

    func testLastDuplicateKeyWins() {
        XCTAssertEqual(
            WeatherJSON.parse(#"{"a": 1, "a": 2}"#),
            .object(["a": .number("2")])
        )
    }

    func testNumberConversions() {
        XCTAssertEqual(WeatherNumber.double("21.6"), 21.6)
        XCTAssertEqual(WeatherNumber.double(" 1e2 "), 100)
        XCTAssertEqual(WeatherNumber.double(".5"), 0.5)
        XCTAssertEqual(WeatherNumber.double("3."), 3)
        XCTAssertEqual(WeatherNumber.double("7f"), 7)
        XCTAssertEqual(WeatherNumber.double("Infinity"), .infinity)
        XCTAssertTrue(WeatherNumber.double("NaN")?.isNaN == true)
        XCTAssertNil(WeatherNumber.double("null"))
        XCTAssertNil(WeatherNumber.double("1,5"))
        XCTAssertNil(WeatherNumber.double(""))

        XCTAssertEqual(WeatherNumber.int("61"), 61)
        XCTAssertEqual(WeatherNumber.int("-1"), -1)
        XCTAssertEqual(WeatherNumber.int("+5"), 5)
        XCTAssertNil(WeatherNumber.int("2.0"))
        XCTAssertNil(WeatherNumber.int("2147483648"))
        XCTAssertEqual(WeatherNumber.long("2147483648"), 2_147_483_648)
        XCTAssertNil(WeatherNumber.long("9223372036854775808"))
    }
}
