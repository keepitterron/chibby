// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

public enum Speeds {

    /// The Doppler speed of each fix, or the one implied by the previous fix; a first fix without
    /// Doppler has none.
    public static func perFix(_ fixes: [Fix]) -> [Double] {
        fixes.indices.compactMap { index in
            if let speed = fixes[index].speedMps { return speed }
            return index > 0 ? MotionDetector.impliedSpeed(from: fixes[index - 1], to: fixes[index]) : nil
        }
    }

    /// The highest of the moving medians of three consecutive values: an isolated spike is not a
    /// maximum. With fewer than three values, the lowest, for the same reason.
    public static func robustMax(_ values: [Double]) -> Double? {
        values.count < 3 ? values.min() : MovingMedian.of(values, window: 3).max()
    }

    /// `nil` over no time at all.
    public static func average(meters: Double, millis: Int64) -> Double? {
        millis <= 0 ? nil : meters / (Double(millis) / 1_000)
    }
}

enum MovingMedian {

    /// The median of every run of `window` consecutive values; `window` is odd.
    static func of(_ values: [Double], window: Int) -> [Double] {
        guard values.count >= window else { return [] }
        return (0...(values.count - window)).map { values[$0..<($0 + window)].sorted()[window / 2] }
    }
}
