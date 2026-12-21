// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A point on the WGS84 sphere, in decimal degrees.
public struct LatLon: Equatable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// Great-circle geometry on a sphere of ``earthRadiusMeters``.
public enum GeoMath {

    public static let earthRadiusMeters = 6_371_000.0

    public static func haversineMeters(_ a: LatLon, _ b: LatLon) -> Double {
        let dLat = radians(b.latitude - a.latitude)
        let dLon = radians(b.longitude - a.longitude)
        let h = sin(dLat / 2) * sin(dLat / 2)
            + cos(radians(a.latitude)) * cos(radians(b.latitude)) * sin(dLon / 2) * sin(dLon / 2)
        return earthRadiusMeters * 2 * atan2(h.squareRoot(), (1 - h).squareRoot())
    }

    /// The shortest signed turn between two bearings, in `(-180, 180]`; positive is clockwise.
    public static func angularDelta(from fromDegrees: Double, to toDegrees: Double) -> Double {
        let turn = (toDegrees - fromDegrees).truncatingRemainder(dividingBy: 360)
        let delta = (turn + 360).truncatingRemainder(dividingBy: 360)
        return delta > 180 ? delta - 360 : delta
    }

    static func radians(_ degrees: Double) -> Double { degrees * (.pi / 180) }

    static func degrees(_ radians: Double) -> Double { radians * (180 / .pi) }
}
