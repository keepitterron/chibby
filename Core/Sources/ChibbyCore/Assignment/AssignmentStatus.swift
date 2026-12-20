// SPDX-License-Identifier: GPL-3.0-or-later

/// The status the dash reports for one assignment record.
public enum AssignmentStatus: UInt8, CaseIterable, Sendable {
    case success = 0x01
    case invalidId = 0x0B
    case invalidParameters = 0x0C
    case alreadyRegistered = 0x0D
    case unknown = 0xFF

    /// The byte the result notification carries.
    public var code: UInt8 { rawValue }

    /// Maps a wire byte to a status; any byte that is not catalogued reads as ``unknown``.
    public static func fromCode(_ code: Int) -> AssignmentStatus {
        allCases.first { Int($0.rawValue) == code } ?? .unknown
    }

    /// The dash holds the record: either freshly registered or already present from an earlier session.
    public var isAccepted: Bool {
        self == .success || self == .alreadyRegistered
    }
}
