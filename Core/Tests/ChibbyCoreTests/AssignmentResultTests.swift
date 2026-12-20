// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class AssignmentResultTests: XCTestCase {

    func testAcceptedFunctionRegistrationWithoutErrorPosition() throws {
        let result = try AssignmentResultParser.parse(Data([0x01, 0x00, 0x09, 0x01]))
        XCTAssertEqual(0x01, result.recordType)
        XCTAssertEqual(9, result.requestId)
        XCTAssertEqual(.success, result.status)
        XCTAssertNil(result.errorPosition)
        XCTAssertTrue(result.status.isAccepted)
    }

    func testRequestIdIsBigEndian() throws {
        XCTAssertEqual(300, try AssignmentResultParser.parse(Data([0x02, 0x01, 0x2C, 0x01])).requestId)
    }

    func testAlreadyRegisteredIsAccepted() throws {
        let result = try AssignmentResultParser.parse(Data([0x01, 0x00, 0x03, 0x0D]))
        XCTAssertEqual(.alreadyRegistered, result.status)
        XCTAssertTrue(result.status.isAccepted)
    }

    func testInvalidParametersWithErrorPosition() throws {
        let result = try AssignmentResultParser.parse(Data([0x02, 0x00, 0x0B, 0x0C, 0x04]))
        XCTAssertEqual(.invalidParameters, result.status)
        XCTAssertEqual(4, result.errorPosition)
        XCTAssertFalse(result.status.isAccepted)
    }

    func testInvalidIdIsRejected() throws {
        let result = try AssignmentResultParser.parse(Data([0x02, 0x00, 0x0B, 0x0B]))
        XCTAssertEqual(.invalidId, result.status)
        XCTAssertFalse(result.status.isAccepted)
    }

    func testUnknownStatusCodeMapsToUnknown() throws {
        let result = try AssignmentResultParser.parse(Data([0x01, 0x00, 0x01, 0x7F]))
        XCTAssertEqual(.unknown, result.status)
        XCTAssertFalse(result.status.isAccepted)
    }

    func testRejectsPayloadShorterThanFourBytes() {
        assertThrowsProjectionError(containing: "too small") {
            _ = try AssignmentResultParser.parse(Data([0x01, 0x00, 0x01]))
        }
    }

    func testRejectsPayloadLongerThanFiveBytes() {
        assertThrowsProjectionError(containing: "too big") {
            _ = try AssignmentResultParser.parse(Data([0x01, 0x00, 0x01, 0x01, 0x00, 0x00]))
        }
    }

    func testRejectsUnknownRecordType() {
        assertThrowsProjectionError(containing: "Record type") {
            _ = try AssignmentResultParser.parse(Data([0x07, 0x00, 0x01, 0x01]))
        }
    }

    // MARK: report

    private func ok(_ id: Int) -> AssignmentResult {
        AssignmentResult(recordType: 1, requestId: id, status: .success)
    }

    func testReportIsCleanWhenEveryRecordIsAnswered() {
        let records = AssignmentBuilder.standardSequence()
        let report = AssignmentReport.make(records: records, results: (1...27).map(ok))
        XCTAssertEqual(AssignmentReport(written: 27, accepted: 27, rejected: [], timedOut: []), report)
        XCTAssertTrue(report.isClean)
    }

    func testReportCountsAlreadyRegisteredAsAccepted() {
        let records = AssignmentBuilder.standardSequence(includeColors: false)
        let results = (1...10).map { AssignmentResult(recordType: 1, requestId: $0, status: .alreadyRegistered) }
        XCTAssertTrue(AssignmentReport.make(records: records, results: results).isClean)
    }

    func testReportSplitsRejectedAndTimedOut() {
        let records = AssignmentBuilder.standardSequence(includeColors: false)
        let bad = AssignmentResult(recordType: 1, requestId: 4, status: .invalidParameters, errorPosition: 3)
        var results = (1...10).filter { $0 != 4 && $0 != 7 }.map(ok)
        results.append(bad)
        let report = AssignmentReport.make(records: records, results: results)
        XCTAssertEqual(10, report.written)
        XCTAssertEqual(8, report.accepted)
        XCTAssertEqual([bad], report.rejected)
        XCTAssertEqual([7], report.timedOut)
        XCTAssertFalse(report.isClean)
    }

    func testFirstResultPerIdDecidesAndStrayIdsAreIgnored() {
        let records = Array(AssignmentBuilder.standardSequence().prefix(1))
        let bad = AssignmentResult(recordType: 1, requestId: 1, status: .invalidId)
        let report = AssignmentReport.make(records: records, results: [bad, ok(1), ok(99)])
        XCTAssertEqual([bad], report.rejected)
        XCTAssertEqual(0, report.accepted)
    }

    func testEndSentinelIsNotCounted() {
        let records = Array(AssignmentBuilder.standardSequence().prefix(1)) + [.endAssignment]
        let report = AssignmentReport.make(records: records, results: [ok(1)])
        XCTAssertEqual(1, report.written)
        XCTAssertTrue(report.isClean)
    }

    func testRawNotificationsSkipUnparseablePayloads() {
        let records = Array(AssignmentBuilder.standardSequence().prefix(2))
        let notifications = [Data([0x01, 0x00, 0x01, 0x01]), Data([0x03]), Data([0x01, 0x00, 0x02, 0x0D])]
        let report = AssignmentReport.make(records: records, notifications: notifications)
        XCTAssertEqual(2, report.accepted)
        XCTAssertTrue(report.isClean)
    }

    func testPerRecordTimeoutIs300Milliseconds() {
        XCTAssertEqual(0.3, AssignmentReport.perRecordTimeout)
    }
}
