// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Decoders for the raw bytes of the Vehicle Information characteristics.
public enum VehicleInfoParsers {

    /// The first byte as an unsigned number; 0 when the payload is missing or empty.
    public static func parseSingleByte(_ data: Data?) -> Int {
        guard let data, let first = data.first else { return 0 }
        return Int(first)
    }

    /// The series code is a little-endian 16-bit value printed as four upper-case hex digits:
    /// `[0x36, 0x05]` is series "0536". Anything but exactly 2 bytes gives an empty string.
    public static func parseSeriesCode(_ data: Data?) -> String {
        guard let data, data.count == 2 else { return "" }
        let bytes = [UInt8](data)
        let value = Int(bytes[0]) | (Int(bytes[1]) << 8)
        return String(format: "%04X", value)
    }
}
