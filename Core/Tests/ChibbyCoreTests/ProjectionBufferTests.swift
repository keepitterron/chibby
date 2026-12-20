// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import ChibbyCore

final class ProjectionBufferTests: XCTestCase {

    func testShouldWriteSingleZeroByteWhenTextIsEmpty() throws {
        var out: [UInt8] = []
        try ProjectionBuffer.putTlvText(&out, text: "", colorId: nil, maxBytes: ProjectionBuffer.maxTextBytes)
        XCTAssertEqual([0x00], out)

        var outNil: [UInt8] = []
        try ProjectionBuffer.putTlvText(&outNil, text: nil, colorId: nil, maxBytes: ProjectionBuffer.maxTextBytes)
        XCTAssertEqual([0x00], outNil)
    }

    func testShouldThrowWhenTextIsNotEmptyAndColorIdIsNull() {
        var out: [UInt8] = []
        assertThrowsProjectionError(containing: "color") {
            try ProjectionBuffer.putTlvText(&out, text: "Hola", colorId: nil, maxBytes: ProjectionBuffer.maxTextBytes)
        }
    }

    func testShouldThrowWhenTextIsEmptyAndColorIdIsNotNull() {
        var out: [UInt8] = []
        assertThrowsProjectionError(containing: "color") {
            try ProjectionBuffer.putTlvText(&out, text: "", colorId: .pureWhite, maxBytes: ProjectionBuffer.maxTextBytes)
        }
    }

    func testShouldWriteLenTextAndColorWhenTextIsPresent() throws {
        var out: [UInt8] = []
        try ProjectionBuffer.putTlvText(&out, text: "Menu", colorId: .pureWhite, maxBytes: ProjectionBuffer.maxTextBytes)
        XCTAssertEqual([0x04, 0x4D, 0x65, 0x6E, 0x75, 0x00], out)
    }

    func testShouldWriteNoBytesWhenOmittableIdIsNull() {
        var out: [UInt8] = []
        ProjectionBuffer.putIdOrOmit(&out, nil)
        XCTAssertEqual(0, out.count)
    }

    func testShouldWriteOneByteWhenOmittableIdIsPresent() {
        var out: [UInt8] = []
        ProjectionBuffer.putIdOrOmit(&out, 0x05)
        XCTAssertEqual([0x05], out)
    }

    func testShouldWriteExplicitZeroWhenSentinelIdIsNull() {
        var out: [UInt8] = []
        ProjectionBuffer.putIdOrZero(&out, nil)
        XCTAssertEqual([0x00], out)
    }

    func testShouldWriteOneByteWhenSentinelIdIsPresent() {
        var out: [UInt8] = []
        ProjectionBuffer.putIdOrZero(&out, 0x07)
        XCTAssertEqual([0x07], out)
    }

    func testShouldNotSplitMultiByteCodePointWhenTruncating() {
        // 20 times 'ñ' (each 2 bytes UTF-8), total 40 bytes. With maxBytes=30 -> 15 chars = 30 bytes
        let textSpan = String(repeating: "ñ", count: 20)
        let truncated = ProjectionBuffer.truncateUtf8(textSpan, maxBytes: 30)
        XCTAssertEqual(30, truncated.count)
        XCTAssertEqual(String(repeating: "ñ", count: 15), String(decoding: truncated, as: UTF8.self))

        // 8 emoji music notes (each 4 bytes UTF-8), total 32 bytes. With maxBytes=30 -> 7 = 28 bytes
        let emojis = String(repeating: "🎵", count: 8)
        let truncatedEmojis = ProjectionBuffer.truncateUtf8(emojis, maxBytes: 30)
        XCTAssertEqual(28, truncatedEmojis.count)
        XCTAssertEqual(String(repeating: "🎵", count: 7), String(decoding: truncatedEmojis, as: UTF8.self))
    }

    /// The budget counts code points, not grapheme clusters: a decomposed accent may be kept
    /// apart from its base letter, exactly as a code-point cut does.
    func testTruncationCountsCodePointsNotGraphemes() {
        let decomposed = String(repeating: "a", count: 29) + "e\u{0301}"
        XCTAssertEqual(Array((String(repeating: "a", count: 29) + "e").utf8), ProjectionBuffer.truncateUtf8(decomposed, maxBytes: 30))
    }

    func testPopupTextIsTruncatedToNinetyBytes() throws {
        var out: [UInt8] = []
        try ProjectionBuffer.putTlvText(&out, text: String(repeating: "x", count: 120), colorId: .pureWhite, maxBytes: ProjectionBuffer.maxPopupTextBytes)
        XCTAssertEqual(90, out[0])
        XCTAssertEqual(92, out.count)
    }

    func testShouldReportPresenceCorrectly() {
        XCTAssertFalse(ProjectionBuffer.isPresent(nil as Int?))
        XCTAssertFalse(ProjectionBuffer.isPresent(nil as IconId?))
        XCTAssertFalse(ProjectionBuffer.isPresent(0))
        XCTAssertFalse(ProjectionBuffer.isPresent(IconId.icNone))
        XCTAssertTrue(ProjectionBuffer.isPresent(1))
        XCTAssertTrue(ProjectionBuffer.isPresent(IconId.daTurnRight))
        XCTAssertTrue(ProjectionBuffer.isPresent(255))
    }
}
