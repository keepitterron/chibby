// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

public enum FixVerdict: Equatable, Sendable {
    case accepted
    case rejectedTime
    case rejectedAccuracy
    case rejectedJump
}

/// Drops fixes that would lie about the route: out of order, too imprecise, or a jump no motorcycle
/// makes. It does not smooth; the track keeps what was measured.
///
/// Its only state is the last accepted fix. Owned by the recorder that feeds it, one per segment.
public struct FixFilter: Sendable {

    public static let maxAccuracyMeters = 25.0

    /// 306 km/h.
    public static let maxSpeedMps = 85.0
    private static let dopplerWindowMillis: Int64 = 5_000
    private static let dopplerMarginMps = 20.0

    private var last: Fix?

    public init() {}

    public mutating func accept(_ fix: Fix) -> FixVerdict {
        if let last, fix.timeMillis <= last.timeMillis { return .rejectedTime }
        if let accuracy = fix.horizontalAccuracyMeters, accuracy > Self.maxAccuracyMeters {
            return .rejectedAccuracy
        }
        if let last, Self.isJump(from: last, to: fix) { return .rejectedJump }
        last = fix
        return .accepted
    }

    private static func isJump(from: Fix, to: Fix) -> Bool {
        let implied = MotionDetector.impliedSpeed(from: from, to: to)
        if implied > maxSpeedMps { return true }
        if to.timeMillis - from.timeMillis > dopplerWindowMillis { return false }
        guard let start = from.speedMps, let end = to.speedMps else { return false }
        return start >= 0 && end >= 0 && implied > max(start, end) + dopplerMarginMps
    }
}
