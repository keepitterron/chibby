// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The small drawing of a ride for the list: Douglas-Peucker down to ``maxPoints``, stored as an
/// encoded polyline at 1e-5 precision so the list never has to open a track.
public enum RoutePreview {

    public static let maxPoints = 64
    private static let precision = 1e5

    public static func simplify(_ points: [LatLon], maxPoints: Int = maxPoints) -> [LatLon] {
        if points.count <= 2 { return points }
        let limit = max(maxPoints, 2)
        var tolerance = 1.0
        var result = douglasPeucker(points, toleranceMeters: tolerance)
        while result.count > limit {
            tolerance *= 2
            result = douglasPeucker(points, toleranceMeters: tolerance)
        }
        return result
    }

    public static func encode(_ points: [LatLon]) -> String {
        var bytes: [UInt8] = []
        var lastLat: Int64 = 0
        var lastLon: Int64 = 0
        for point in points {
            let lat = RideRounding.int64(point.latitude * precision)
            let lon = RideRounding.int64(point.longitude * precision)
            append(lat &- lastLat, to: &bytes)
            append(lon &- lastLon, to: &bytes)
            lastLat = lat
            lastLon = lon
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// The points of an encoded polyline. One cut short or malformed gives the points before the damage.
    public static func decode(_ encoded: String) -> [LatLon] {
        let bytes = Array(encoded.utf8)
        var points: [LatLon] = []
        var index = 0
        var lat: Int64 = 0
        var lon: Int64 = 0

        func next() -> Int64? {
            var shift: Int64 = 0
            var result: Int64 = 0
            while index < bytes.count, bytes[index] >= 63, shift < 64 {
                let chunk = Int64(bytes[index]) - 63
                index += 1
                result |= (chunk & 0x1f) << shift
                shift += 5
                if chunk < 0x20 { return result & 1 != 0 ? ~(result >> 1) : result >> 1 }
            }
            return nil
        }

        while index < bytes.count {
            guard let dLat = next(), let dLon = next() else { break }
            lat &+= dLat
            lon &+= dLon
            points.append(LatLon(latitude: Double(lat) / precision, longitude: Double(lon) / precision))
        }
        return points
    }

    private static func append(_ value: Int64, to bytes: inout [UInt8]) {
        var rest = value < 0 ? ~(value << 1) : value << 1
        while rest >= 0x20 {
            bytes.append(UInt8(0x20 | (rest & 0x1f)) + 63)
            rest >>= 5
        }
        bytes.append(UInt8(rest) + 63)
    }

    private static func douglasPeucker(_ points: [LatLon], toleranceMeters: Double) -> [LatLon] {
        let end = points.count - 1
        let plane = project(points)
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[end] = true
        var stack = [(0, end)]
        while let (first, last) = stack.popLast() {
            var farthest: Int?
            var farthestDistance = toleranceMeters
            for i in (first + 1)..<max(last, first + 1) {
                let distance = distanceToSegment(plane[i], plane[first], plane[last])
                if distance > farthestDistance {
                    farthest = i
                    farthestDistance = distance
                }
            }
            if let farthest {
                keep[farthest] = true
                stack.append((first, farthest))
                stack.append((farthest, last))
            }
        }
        return zip(points, keep).filter(\.1).map(\.0)
    }

    /// Metres on a local equirectangular projection, good at the scale of one ride.
    private static func project(_ points: [LatLon]) -> [(x: Double, y: Double)] {
        let shrink = cos(GeoMath.radians(points[0].latitude))
        return points.map { point in
            (
                x: GeoMath.radians(point.longitude) * shrink * GeoMath.earthRadiusMeters,
                y: GeoMath.radians(point.latitude) * GeoMath.earthRadiusMeters
            )
        }
    }

    private static func distanceToSegment(
        _ p: (x: Double, y: Double),
        _ a: (x: Double, y: Double),
        _ b: (x: Double, y: Double)
    ) -> Double {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        let along = lengthSquared == 0 ? 0 : ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared
        let t = min(max(along, 0), 1)
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}
