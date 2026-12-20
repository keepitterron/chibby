// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The dash's answer to one assignment record, notified on Assignment.Control.
public struct AssignmentResult: Hashable, Sendable {
    public let recordType: Int
    public let requestId: Int
    public let status: AssignmentStatus
    public let errorPosition: Int?

    public init(recordType: Int, requestId: Int, status: AssignmentStatus, errorPosition: Int? = nil) {
        self.recordType = recordType
        self.requestId = requestId
        self.status = status
        self.errorPosition = errorPosition
    }
}

/// Parses `[recordType, idHi, idLo, status, errorPosition?]`, 4 or 5 bytes.
public enum AssignmentResultParser {

    public static func parse(_ payload: Data) throws -> AssignmentResult {
        let bytes = [UInt8](payload)
        try require(bytes.count >= 4, "Unexpected AssignmentResult | It's too small: size=\(bytes.count)")
        try require(bytes.count <= 5, "Unexpected AssignmentResult | It's too big: size=\(bytes.count)")

        let recordType = Int(bytes[0])
        try require(
            bytes[0] == AssignmentRecord.recordFunction || bytes[0] == AssignmentRecord.recordColor,
            "Unexpected AssignmentResult | Record type not valid: 0x\(String(format: "%02X", recordType))")

        let requestId = (Int(bytes[1]) << 8) | Int(bytes[2])
        let status = AssignmentStatus.fromCode(Int(bytes[3]))
        let errorPosition = bytes.count == 5 ? Int(bytes[4]) : nil
        return AssignmentResult(recordType: recordType, requestId: requestId, status: status, errorPosition: errorPosition)
    }
}
