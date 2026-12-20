// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The 2-byte firmware version exposed by the DFU service, each part as two decimal digits.
public struct FirmwareVersion: Hashable, Sendable {
    public let major: String
    public let minor: String

    public init(major: String, minor: String) {
        self.major = major
        self.minor = minor
    }

    /// `major.minor`, for example `01.04`.
    public var versionString: String { "\(major).\(minor)" }
}

public enum FirmwareVersionParser {

    /// `nil` when the payload is missing or shorter than 2 bytes; bytes past the second are ignored.
    public static func parse(_ data: Data?) -> FirmwareVersion? {
        guard let data, data.count >= 2 else { return nil }
        let bytes = [UInt8](data)
        return FirmwareVersion(
            major: String(format: "%02d", Int(bytes[0])),
            minor: String(format: "%02d", Int(bytes[1])))
    }
}
