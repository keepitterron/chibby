// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

public enum MotionState: Equatable, Sendable {
    case moving
    case stopped
}

/// Moving or stopped, with hysteresis so a traffic light does not flip the sampling: moving from
/// ``startMovingMps``, stopped after ``stopAfterMillis`` below ``stoppedBelowMps``. The speed is the
/// Doppler one when the fix has it, implied from the previous fix when it does not.
///
/// Owned by whoever feeds it, one per segment.
public struct MotionDetector: Sendable {

    public static let startMovingMps = 2.5
    public static let stoppedBelowMps = 1.0
    public static let stopAfterMillis: Int64 = 10_000

    public private(set) var state: MotionState = .stopped

    /// When the current stop began; `nil` while moving or before the first fix.
    public private(set) var stoppedSinceMillis: Int64?

    private var previous: Fix?
    private var slowSinceMillis: Int64?

    public init() {}

    @discardableResult
    public mutating func update(_ fix: Fix) -> MotionState {
        let speed = fix.speedMps ?? previous.map { Self.impliedSpeed(from: $0, to: fix) } ?? 0
        switch state {
        case .stopped:
            if speed >= Self.startMovingMps {
                state = .moving
                stoppedSinceMillis = nil
                slowSinceMillis = nil
            } else if stoppedSinceMillis == nil {
                stoppedSinceMillis = fix.timeMillis
            }
        case .moving:
            if speed < Self.stoppedBelowMps {
                let slowSince = slowSinceMillis ?? fix.timeMillis
                slowSinceMillis = slowSince
                if fix.timeMillis - slowSince >= Self.stopAfterMillis {
                    state = .stopped
                    stoppedSinceMillis = slowSince
                    slowSinceMillis = nil
                }
            } else {
                slowSinceMillis = nil
            }
        }
        previous = fix
        return state
    }

    public func stoppedForMillis(now nowMillis: Int64) -> Int64 {
        stoppedSinceMillis.map { nowMillis - $0 } ?? 0
    }

    /// The straight-line speed between two fixes, in m/s; zero when no time passed.
    public static func impliedSpeed(from: Fix, to: Fix) -> Double {
        let seconds = Double(to.timeMillis - from.timeMillis) / 1_000
        return seconds <= 0 ? 0 : GeoMath.haversineMeters(from.position, to.position) / seconds
    }
}
