// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Status byte of a receipt.
public enum ReceiptStatus: UInt8, CaseIterable, Sendable {
    case success = 0x01
    case successAlt = 0x00
    case invalidCommand = 0x0B
    case invalidParameters = 0x0C
    case alreadyRegistered = 0x0D
    case unknown = 0xFF

    public var code: UInt8 { rawValue }

    /// The status for `code`, or ``unknown`` when the code is not one of the listed ones.
    public static func fromCode(_ code: Int) -> ReceiptStatus {
        allCases.first { Int($0.rawValue) == code } ?? .unknown
    }
}

/// The cluster's answer to a frame, notified on the DataCommunication ControlPoint. Two receipts
/// are equal when their ``requestId`` matches, whatever the rest.
public struct Receipt: Hashable, Sendable {
    public let commandId: CommandId
    public let requestId: Int
    public let status: ReceiptStatus

    /// Offset of the byte the cluster rejected, present only on 4-byte receipts.
    public let errorPosition: Int?

    public init(commandId: CommandId, requestId: Int, status: ReceiptStatus, errorPosition: Int? = nil) {
        self.commandId = commandId
        self.requestId = requestId
        self.status = status
        self.errorPosition = errorPosition
    }

    public var isSuccess: Bool { status == .success || status == .successAlt }

    public static func == (lhs: Receipt, rhs: Receipt) -> Bool {
        lhs.requestId == rhs.requestId
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(requestId)
    }
}

/// Decodes a receipt payload: command, request id, status and, optionally, an error position.
public enum ReceiptParser {

    /// Throws ``ProjectionError`` when the payload is shorter than 3 bytes, longer than 4, or
    /// names an unknown command.
    public static func parse(_ payload: Data) throws -> Receipt {
        let bytes = [UInt8](payload)
        if bytes.count < 3 {
            throw ProjectionError("Unexpected Receipt | It's too small: size=\(bytes.count)")
        }
        if bytes.count > 4 {
            throw ProjectionError("Unexpected Receipt | It's too big: size=\(bytes.count)")
        }

        let cmdRaw = Int(bytes[0])
        guard let cmdId = CommandId.fromValue(cmdRaw) else {
            throw ProjectionError("Unexpected Receipt | Receipt Id not valid: 0x" + String(format: "%02X", cmdRaw))
        }

        let reqId = Int(bytes[1])
        let status = ReceiptStatus.fromCode(Int(bytes[2]))
        let errorPosition = bytes.count == 4 ? Int(bytes[3]) : nil

        return Receipt(commandId: cmdId, requestId: reqId, status: status, errorPosition: errorPosition)
    }
}
