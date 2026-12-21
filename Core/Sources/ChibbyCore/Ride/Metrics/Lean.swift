// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The lean the physics asks for to take that turn at that speed, `atan(v·ω/g)`, from the receiver's
/// speed and the rate of change of its bearing. An estimate, not a measurement: the phone's inertial
/// sensors are not used because nobody knows how it is mounted. Positive leans right.
///
/// A turn that would need more than ``maxDegrees`` is a bearing glitch, not a lean: it gives no
/// estimate, rather than one pinned to the ceiling. A maximum is the moving median of
/// ``maxWindow``: held for most of a few seconds, so two glitches in a row do not make it.
public enum Lean {

    public static let minSpeedMps = 5.0
    public static let maxDegrees = 55.0
    public static let maxWindow = 5
    private static let gravity = 9.80665

    public static func estimate(
        speedMps: Double,
        fromBearing: Double,
        toBearing: Double,
        intervalMillis: Int64
    ) -> Double? {
        if speedMps < minSpeedMps || intervalMillis <= 0 { return nil }
        let turn = GeoMath.radians(GeoMath.angularDelta(from: fromBearing, to: toBearing))
        let omega = turn / (Double(intervalMillis) / 1_000)
        let lean = GeoMath.degrees(atan(speedMps * omega / gravity))
        return abs(lean) <= maxDegrees ? lean : nil
    }

    /// One place per consecutive pair of fixes, `nil` where there is no estimate.
    public static func aligned(_ fixes: [Fix]) -> [Double?] {
        zip(fixes, fixes.dropFirst()).map { a, b in
            guard let from = a.bearingDegrees, let to = b.bearingDegrees else { return nil }
            let implied = MotionDetector.impliedSpeed(from: a, to: b)
            return estimate(
                speedMps: ((a.speedMps ?? implied) + (b.speedMps ?? implied)) / 2,
                fromBearing: from,
                toBearing: to,
                intervalMillis: b.timeMillis - a.timeMillis
            )
        }
    }

    /// The estimates alone, in order.
    public static func series(_ fixes: [Fix]) -> [Double] { aligned(fixes).compactMap { $0 } }

    public static func maxRight(_ series: [Double]) -> Double? {
        movingMedians(series).filter { $0 > 0 }.max()
    }

    public static func maxLeft(_ series: [Double]) -> Double? {
        movingMedians(series).filter { $0 < 0 }.min().map { -$0 }
    }

    private static func movingMedians(_ series: [Double]) -> [Double] {
        series.count < maxWindow ? series : MovingMedian.of(series, window: maxWindow)
    }
}
