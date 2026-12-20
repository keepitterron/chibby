// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class ReceiptParserTests: XCTestCase {

    func testParseGoldenVectorG5OkReceipt() throws {
        let receipt = try ReceiptParser.parse(Data([0x01, 0x01, 0x01]))

        XCTAssertEqual(CommandId.mysteryBox, receipt.commandId)
        XCTAssertEqual(0x01, receipt.requestId)
        XCTAssertEqual(ReceiptStatus.success, receipt.status)
        XCTAssertNil(receipt.errorPosition)
        XCTAssertTrue(receipt.isSuccess)
    }

    func testParseLegacyOkReceiptWithZeroStatus() throws {
        let receipt = try ReceiptParser.parse(Data([0x01, 0x01, 0x00]))

        XCTAssertEqual(CommandId.mysteryBox, receipt.commandId)
        XCTAssertEqual(0x01, receipt.requestId)
        XCTAssertEqual(ReceiptStatus.successAlt, receipt.status)
        XCTAssertNil(receipt.errorPosition)
        XCTAssertTrue(receipt.isSuccess)
    }

    func testParseGoldenVectorG6ErrorReceiptWithPosition() throws {
        let receipt = try ReceiptParser.parse(Data([0x01, 0x01, 0x0C, 0x04]))

        XCTAssertEqual(CommandId.mysteryBox, receipt.commandId)
        XCTAssertEqual(0x01, receipt.requestId)
        XCTAssertEqual(ReceiptStatus.invalidParameters, receipt.status)
        XCTAssertEqual(4, receipt.errorPosition)
        XCTAssertFalse(receipt.isSuccess)
    }

    func testParseRequestSabModeReceipt() throws {
        let receipt = try ReceiptParser.parse(Data([0x0A, 0x05, 0x01]))

        XCTAssertEqual(CommandId.requestSabMode, receipt.commandId)
        XCTAssertEqual(0x05, receipt.requestId)
        XCTAssertEqual(ReceiptStatus.success, receipt.status)
        XCTAssertNil(receipt.errorPosition)
        XCTAssertTrue(receipt.isSuccess)
    }

    func testParseUnlistedStatusIsUnknown() throws {
        let receipt = try ReceiptParser.parse(Data([0x01, 0xFE, 0x42]))
        XCTAssertEqual(0xFE, receipt.requestId)
        XCTAssertEqual(ReceiptStatus.unknown, receipt.status)
        XCTAssertFalse(receipt.isSuccess)
    }

    func testParseTooSmallPayloadThrows() {
        assertThrowsProjectionError(containing: "too small") {
            _ = try ReceiptParser.parse(Data([0x01, 0x01]))
        }
    }

    func testParseTooBigPayloadThrows() {
        assertThrowsProjectionError(containing: "too big") {
            _ = try ReceiptParser.parse(Data([0x01, 0x01, 0x00, 0x00, 0x00]))
        }
    }

    func testParseInvalidCommandIdThrows() {
        assertThrowsProjectionError(containing: "not valid") {
            _ = try ReceiptParser.parse(Data([0x7F, 0x01, 0x00]))
        }
    }

    /// A payload that is a slice of a larger buffer parses from its own first byte.
    func testParseSlicedData() throws {
        let buffer = Data([0xAA, 0x01, 0x07, 0x01])
        let receipt = try ReceiptParser.parse(buffer.dropFirst())
        XCTAssertEqual(CommandId.mysteryBox, receipt.commandId)
        XCTAssertEqual(0x07, receipt.requestId)
    }

    func testReceiptsAreEqualIfAndOnlyIfRequestIdMatches() {
        let r1 = Receipt(commandId: .mysteryBox, requestId: 5, status: .success)
        let r2 = Receipt(commandId: .popUp, requestId: 5, status: .invalidParameters, errorPosition: 4)
        let r3 = Receipt(commandId: .mysteryBox, requestId: 6, status: .success)

        XCTAssertEqual(r1, r2)
        XCTAssertNotEqual(r1, r3)
        XCTAssertEqual(r1.hashValue, r2.hashValue)
    }
}
