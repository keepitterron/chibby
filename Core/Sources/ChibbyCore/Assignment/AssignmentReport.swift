// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Outcome of one full assignment batch.
public struct AssignmentReport: Equatable, Sendable {
    /// Records written, not counting the end sentinel.
    public let written: Int
    /// Records the dash holds (registered now or already present).
    public let accepted: Int
    /// Results that carried a failure status, in record order.
    public let rejected: [AssignmentResult]
    /// Request ids that got no answer, in record order.
    public let timedOut: [Int]

    public init(written: Int, accepted: Int, rejected: [AssignmentResult], timedOut: [Int]) {
        self.written = written
        self.accepted = accepted
        self.rejected = rejected
        self.timedOut = timedOut
    }

    /// Every record was accepted and answered.
    public var isClean: Bool { rejected.isEmpty && timedOut.isEmpty }
}

extension AssignmentReport {

    /// How long to wait for the result of one record before counting it as unanswered, in seconds.
    public static let perRecordTimeout: TimeInterval = 0.3

    /// Classifies the answers to a written batch. For each record with a request id, the first result
    /// with that id decides: accepted statuses count as accepted, other statuses are rejected, and no
    /// result at all is a time-out. Results for ids that are not in the batch are ignored.
    public static func make(records: [AssignmentRecord], results: [AssignmentResult]) -> AssignmentReport {
        var firstByRequestId: [Int: AssignmentResult] = [:]
        for result in results where firstByRequestId[result.requestId] == nil {
            firstByRequestId[result.requestId] = result
        }
        var accepted = 0
        var written = 0
        var rejected: [AssignmentResult] = []
        var timedOut: [Int] = []
        for record in records {
            if case .endAssignment = record { continue }
            written += 1
            guard let id = record.requestId?.intValue else { continue }
            if let result = firstByRequestId[id] {
                if result.status.isAccepted { accepted += 1 } else { rejected.append(result) }
            } else {
                timedOut.append(id)
            }
        }
        return AssignmentReport(written: written, accepted: accepted, rejected: rejected, timedOut: timedOut)
    }

    /// Same as ``make(records:results:)`` from raw notification payloads. Payloads that are not
    /// assignment results (the dash answers the end sentinel with an event) are skipped.
    public static func make(records: [AssignmentRecord], notifications: [Data]) -> AssignmentReport {
        make(records: records, results: notifications.compactMap { try? AssignmentResultParser.parse($0) })
    }
}
