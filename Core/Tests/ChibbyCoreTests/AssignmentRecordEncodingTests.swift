// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import ChibbyCore

final class AssignmentRecordEncodingTests: XCTestCase {

    private let testId = RequestId16(lo: 0x34, hi: 0x12)

    func testFunctionRecordGoldenVectorG1() {
        let record = AssignmentRecord.function(requestId: testId, functionId: .volumeUp, mode: 0x02)
        XCTAssertEqual([0x01, 0x12, 0x34, 0x05, 0x02], record.encode())
    }

    func testFunctionHidVolumeUpGoldenVectorG2() {
        let record = AssignmentRecord.functionHid(
            requestId: testId, functionId: .volumeUp, usagePage: 0x07, usage: 0x80, trailer: 0x00)
        XCTAssertEqual([0x01, 0x12, 0x34, 0x05, 0x01, 0x07, 0x80, 0x00], record.encode())
    }

    func testFunctionHidVolumeDownGoldenVectorG3() {
        let record = AssignmentRecord.functionHid(
            requestId: testId, functionId: .volumeDown, usagePage: 0x07, usage: 0x81, trailer: 0x00)
        XCTAssertEqual([0x01, 0x12, 0x34, 0x06, 0x01, 0x07, 0x81, 0x00], record.encode())
    }

    func testColorRecordGoldenVectorG4() {
        let record = AssignmentRecord.color(requestId: testId, colorId: .negative, rgb: RGB(0xD6, 0x47, 0x47))
        XCTAssertEqual([0x02, 0x12, 0x34, 0x02, 0xD6, 0x47, 0x47], record.encode())
    }

    func testEndAssignmentIsTheSingleByte03() {
        XCTAssertEqual([0x03], AssignmentRecord.endAssignment.encode())
        XCTAssertNil(AssignmentRecord.endAssignment.requestId)
    }

    func testHighByteFirstGoldenVectorG6() {
        let record = AssignmentRecord.function(requestId: RequestId16(0x0100), functionId: .volumeUp)
        XCTAssertEqual([0x01, 0x01, 0x00, 0x05, 0x02], record.encode())
    }

    func testLowByteAtItsMaximumGoldenVectorG7() {
        let record = AssignmentRecord.function(requestId: RequestId16(0x00FF), functionId: .volumeUp)
        XCTAssertEqual([0x01, 0x00, 0xFF, 0x05, 0x02], record.encode())
    }

    func testEveryRecordWithAnIdWritesItHighByteFirstGoldenVectorG5() {
        let id = RequestId16(0x1234)
        let records: [AssignmentRecord] = [
            .function(requestId: id, functionId: .volumeUp),
            .functionHid(requestId: id, functionId: .volumeDown),
            .color(requestId: id, colorId: .negative, rgb: RGB(0xD6, 0x47, 0x47)),
        ]
        for record in records {
            let encoded = record.encode()
            XCTAssertEqual(0x12, encoded[1], "\(record)")
            XCTAssertEqual(0x34, encoded[2], "\(record)")
        }
    }

    func testRequestIdRoundTripsThroughIntValue() {
        XCTAssertEqual(300, RequestId16(300).intValue)
        XCTAssertEqual(1, RequestId16(1).intValue)
        XCTAssertEqual(65535, RequestId16(65535).intValue)
    }
}
