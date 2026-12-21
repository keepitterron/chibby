// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// First to last fix of a segment, and how much of it was spent moving.
public struct Durations: Equatable, Sendable {

    /// An interval longer than this is a gap: it counts as moving only on its average speed.
    public static let gapMillis: Int64 = 30_000

    public let totalMillis: Int64
    public let movingMillis: Int64

    public init(totalMillis: Int64, movingMillis: Int64) {
        self.totalMillis = totalMillis
        self.movingMillis = movingMillis
    }

    public init(of fixes: [Fix]) {
        guard fixes.count >= 2, let first = fixes.first, let last = fixes.last else {
            self.init(totalMillis: 0, movingMillis: 0)
            return
        }
        var detector = MotionDetector()
        detector.update(first)
        var moving: Int64 = 0
        for (previous, fix) in zip(fixes, fixes.dropFirst()) {
            let state = detector.update(fix)
            let interval = fix.timeMillis - previous.timeMillis
            let counts = interval > Self.gapMillis
                ? MotionDetector.impliedSpeed(from: previous, to: fix) >= MotionDetector.startMovingMps
                : state == .moving
            if counts { moving += interval }
        }
        self.init(totalMillis: last.timeMillis - first.timeMillis, movingMillis: moving)
    }
}
