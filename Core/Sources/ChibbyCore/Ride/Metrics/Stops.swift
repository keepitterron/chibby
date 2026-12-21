// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Why the motorcycle stood still. Its raw values are the stored spelling.
public enum StopKind: String, Codable, Sendable {
    case stopped = "STOPPED"
    case ignitionOff = "IGNITION_OFF"
}

public struct Stop: Equatable, Hashable, Codable, Sendable {
    public let kind: StopKind
    public let latitude: Double
    public let longitude: Double
    public let startMillis: Int64
    public let durationMillis: Int64

    public init(kind: StopKind, latitude: Double, longitude: Double, startMillis: Int64, durationMillis: Int64) {
        self.kind = kind
        self.latitude = latitude
        self.longitude = longitude
        self.startMillis = startMillis
        self.durationMillis = durationMillis
    }
}

public enum Stops {

    public static let minDurationMillis: Int64 = 120_000
    public static let radiusMeters = 50.0

    /// Runs of stopped fixes that stay within ``radiusMeters`` of their first one for at least
    /// ``minDurationMillis``.
    public static func detect(_ fixes: [Fix]) -> [Stop] {
        var detector = MotionDetector()
        var stops: [Stop] = []
        var run: [Fix] = []
        for fix in fixes {
            let stopped = detector.update(fix) == .stopped
            let inside = run.first.map {
                GeoMath.haversineMeters($0.position, fix.position) <= radiusMeters
            } ?? true
            if stopped && inside {
                run.append(fix)
                continue
            }
            if let stop = stop(from: run) { stops.append(stop) }
            run = stopped ? [fix] : []
        }
        if let stop = stop(from: run) { stops.append(stop) }
        return stops
    }

    /// The ignition was off from the last fix of one segment to the first of the next.
    public static func betweenSegments(_ segments: [[Fix]]) -> [Stop] {
        let ridden = segments.filter { !$0.isEmpty }
        return zip(ridden, ridden.dropFirst()).compactMap { previous, next in
            guard let at = previous.last, let restart = next.first else { return nil }
            return Stop(
                kind: .ignitionOff,
                latitude: at.latitude,
                longitude: at.longitude,
                startMillis: at.timeMillis,
                durationMillis: restart.timeMillis - at.timeMillis
            )
        }
    }

    private static func stop(from run: [Fix]) -> Stop? {
        guard run.count >= 2, let first = run.first, let last = run.last else { return nil }
        let duration = last.timeMillis - first.timeMillis
        guard duration >= minDurationMillis else { return nil }
        return Stop(
            kind: .stopped,
            latitude: run.reduce(0) { $0 + $1.latitude } / Double(run.count),
            longitude: run.reduce(0) { $0 + $1.longitude } / Double(run.count),
            startMillis: first.timeMillis,
            durationMillis: duration
        )
    }
}
