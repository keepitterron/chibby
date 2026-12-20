// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import ChibbyCore

final class AsciiFoldingTextSanitizerTests: XCTestCase {

    private let sanitizer = AsciiFoldingTextSanitizer()

    func testFoldsLatinAccentsToAsciiBaseLetters() {
        // Diacritics stripped, em-dash and special ordinal folded to ASCII-safe glyphs.
        XCTAssertEqual("Motley Crue - Cancion No 1", sanitizer.toAscii("Mötley Crüe — Canción Nº 1"))
    }

    func testReplacesUnmappedNonLatinCharactersWithTheFallbackCharacter() {
        // Thai does not decompose to Latin base characters via NFD, so every code point maps to ?.
        XCTAssertEqual("???????", sanitizer.toAscii("เพลงไทย", fallbackChar: "?"))
    }

    func testNeverEmitsAnEmptyStringForNonEmptyInput() {
        XCTAssertEqual("???????", sanitizer.sanitize("เพลงไทย", segmentDisplay: true))
    }

    func testAColorClusterKeepsTheTextIntact() {
        let input = "Mötley Crüe — Canción Nº 1"
        XCTAssertEqual(input, sanitizer.sanitize(input, segmentDisplay: false))
    }

    func testASegmentClusterFoldsToAscii() {
        XCTAssertEqual("Cancion 24C", sanitizer.sanitize("Canción 24°C", segmentDisplay: true))
    }

    /// U+00B0 is neither a diacritic nor a mapped glyph: without a replacement an indicator cluster
    /// would read `24?C`.
    func testFoldsTheDegreeSignAwayInsteadOfTurningItIntoAQuestionMark() {
        XCTAssertEqual("24C", sanitizer.toAscii("24°C"))
        XCTAssertEqual("-3F Snow showers", sanitizer.toAscii("-3°F Snow showers"))
        XCTAssertEqual("24C", sanitizer.sanitize("24°C", segmentDisplay: true))
    }

    /// A replacement that deletes characters can empty a non-empty string, and
    /// `ProjectionBuffer.putTlvText` refuses an empty text with a ColorId present.
    func testNeverFoldsANonEmptyStringDownToNothing() {
        XCTAssertEqual("?", sanitizer.toAscii("°"))
        XCTAssertEqual("?", sanitizer.sanitize("°°°", segmentDisplay: true))
    }

    func testPreservesEmptyInputWithoutPadding() {
        XCTAssertEqual("", sanitizer.toAscii(""))
        XCTAssertEqual("", sanitizer.sanitize("", segmentDisplay: true))
        XCTAssertEqual("", sanitizer.sanitize("", segmentDisplay: false))
    }

    /// One character the cluster cannot draw is one `?`, also outside the basic plane.
    func testAnEmojiOutsideTheBasicPlaneBecomesOneFallbackCharacterNotTwo() {
        XCTAssertEqual("Ok ?", sanitizer.toAscii("Ok 👍"))
        XCTAssertEqual("??", sanitizer.toAscii("🎵🎵"))
    }

    /// Line breaks and tabs pass through; a CRLF pair stays two characters.
    func testKeepsControlWhitespace() {
        XCTAssertEqual("a\r\nb\tc", sanitizer.toAscii("a\r\nb\tc"))
    }
}
