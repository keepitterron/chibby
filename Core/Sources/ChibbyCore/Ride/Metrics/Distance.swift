// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

public enum Distance {

    private static let stationaryBelowMps = 0.5
    private static let maxJitterMeters = 10.0

    private static func isStationary(_ fix: Fix) -> Bool {
        guard let speed = fix.speedMps else { return false }
        return speed >= 0 && speed < stationaryBelowMps
    }

    /// Metres between two fixes; a small drift between two stationary ones is zero.
    static func legMeters(_ a: Fix, _ b: Fix) -> Double {
        let meters = GeoMath.haversineMeters(a.position, b.position)
        return meters <= maxJitterMeters && isStationary(a) && isStationary(b) ? 0 : meters
    }

    /// Great-circle length of one segment, fix to fix. A gap inside it counts as the straight line.
    public static func meters(_ fixes: [Fix]) -> Double {
        zip(fixes, fixes.dropFirst()).reduce(0) { $0 + legMeters($1.0, $1.1) }
    }

    /// What the motorcycle moved with the ignition off between segments was not ridden: nothing is
    /// added.
    public static func rideMeters(_ segments: [[Fix]]) -> Double {
        segments.reduce(0) { $0 + meters($1) }
    }
}
