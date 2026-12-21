// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Rounding to whole numbers for the stored formats: halves go up, towards positive infinity, and a
/// value outside the range of the result saturates. Not a number reads as zero.
enum RideRounding {

    static func int64(_ value: Double) -> Int64 {
        guard !value.isNaN else { return 0 }
        let down = value.rounded(.down)
        let rounded = value - down >= 0.5 ? down + 1 : down
        return Int64(exactly: rounded) ?? (rounded < 0 ? .min : .max)
    }

    static func int32(_ value: Double) -> Int32 { Int32(clamping: int64(value)) }
}
