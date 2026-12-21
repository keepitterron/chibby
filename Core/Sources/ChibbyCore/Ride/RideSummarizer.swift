// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Builds a ``RideSummary`` from the fixes of each segment, in order. Pure.
public enum RideSummarizer {

    /// Bump when any metric changes: older summaries are then rebuilt from their tracks.
    public static let version = 5

    /// `nil` when no segment has a fix.
    public static func summarize(_ segments: [[Fix]], events: [RideEvent] = []) -> RideSummary? {
        let ridden = segments.filter { !$0.isEmpty }
        let all = ridden.flatMap { $0 }
        guard let first = all.first, let last = all.last else { return nil }

        let distance = Distance.rideMeters(ridden)
        let durations = ridden.map(Durations.init(of:))
        let total = durations.reduce(0) { $0 + $1.totalMillis }
        let moving = durations.reduce(0) { $0 + $1.movingMillis }
        let curves = ridden.map(Curves.of)
        let lean = ridden.flatMap(Lean.series)
        let curved = zip(ridden, curves).reduce(0) { sum, pair in
            sum + pair.1.curvinessDegreesPerKm * Distance.meters(pair.0) / 1_000
        }

        return RideSummary(
            summaryVersion: version,
            startMillis: first.timeMillis,
            endMillis: last.timeMillis,
            distanceMeters: distance,
            durationMillis: total,
            movingMillis: moving,
            averageMovingSpeedMps: Speeds.average(meters: distance, millis: moving),
            averageSpeedMps: Speeds.average(meters: distance, millis: total),
            maxSpeedMps: Speeds.robustMax(ridden.flatMap(Speeds.perFix)),
            elevation: Elevation.of(all),
            stops: (ridden.flatMap(Stops.detect) + Stops.betweenSegments(ridden))
                .sorted { $0.startMillis < $1.startMillis },
            curves: CurveStats(
                left: curves.reduce(0) { $0 + $1.left },
                right: curves.reduce(0) { $0 + $1.right },
                curvinessDegreesPerKm: distance > 0 ? curved / (distance / 1_000) : 0
            ),
            maxLeanRightDegrees: Lean.maxRight(lean),
            maxLeanLeftDegrees: Lean.maxLeft(lean),
            splits: Splits.of(ridden),
            preview: RoutePreview.encode(RoutePreview.simplify(all.map(\.position))),
            weather: RideWeather(events: events)
        )
    }
}
