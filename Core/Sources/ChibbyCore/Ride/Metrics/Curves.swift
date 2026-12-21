// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

public struct CurveStats: Equatable, Hashable, Codable, Sendable {
    public let left: Int
    public let right: Int
    public let curvinessDegreesPerKm: Double

    public init(left: Int = 0, right: Int = 0, curvinessDegreesPerKm: Double = 0) {
        self.left = left
        self.right = right
        self.curvinessDegreesPerKm = curvinessDegreesPerKm
    }
}

/// A curve is a run of moving pairs turning the same way at ``minRateDegreesPerSecond`` or more,
/// adding up to at least ``minTurnDegrees``. Curviness is the degrees turned in curves per
/// kilometre: what tells a mountain road from a motorway.
public enum Curves {

    public static let minTurnDegrees = 30.0
    public static let minRateDegreesPerSecond = 3.0

    public static func of(_ fixes: [Fix]) -> CurveStats {
        var left = 0
        var right = 0
        var turned = 0.0
        var run = 0.0

        func close() {
            if abs(run) >= minTurnDegrees {
                if run > 0 { right += 1 } else { left += 1 }
                turned += abs(run)
            }
            run = 0
        }

        for (a, b) in zip(fixes, fixes.dropFirst()) {
            let seconds = Double(b.timeMillis - a.timeMillis) / 1_000
            let speed = b.speedMps ?? MotionDetector.impliedSpeed(from: a, to: b)
            guard let from = a.bearingDegrees, let to = b.bearingDegrees,
                  seconds > 0, speed >= MotionDetector.startMovingMps else {
                close()
                continue
            }
            let delta = GeoMath.angularDelta(from: from, to: to)
            if abs(delta) / seconds < minRateDegreesPerSecond {
                close()
            } else {
                if run != 0, (delta > 0) != (run > 0) { close() }
                run += delta
            }
        }
        close()

        let kilometres = Distance.meters(fixes) / 1_000
        return CurveStats(
            left: left,
            right: right,
            curvinessDegreesPerKm: kilometres > 0 ? turned / kilometres : 0
        )
    }
}
