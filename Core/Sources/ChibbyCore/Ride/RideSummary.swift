// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Everything the log shows about a ride, derived from its segments and recomputable from them: a
/// summary whose ``summaryVersion`` is older than ``RideSummarizer/version`` is rebuilt from the
/// track.
///
/// Encoding leaves out every field that holds its default; decoding gives a missing field its
/// default.
public struct RideSummary: Equatable, Hashable, Sendable {
    public var summaryVersion: Int
    public var startMillis: Int64
    public var endMillis: Int64
    public var distanceMeters: Double

    /// First to last fix of every segment, added up: ignition-off time is not in it.
    public var durationMillis: Int64
    public var movingMillis: Int64
    public var averageMovingSpeedMps: Double?
    public var averageSpeedMps: Double?
    public var maxSpeedMps: Double?
    public var elevation: ElevationStats
    public var stops: [Stop]
    public var curves: CurveStats

    /// Estimated from speed and turn rate; positive on both sides.
    public var maxLeanRightDegrees: Double?
    public var maxLeanLeftDegrees: Double?
    public var splits: [Split]

    /// Encoded polyline of at most ``RoutePreview/maxPoints`` points.
    public var preview: String
    public var weather: RideWeather?

    public init(
        summaryVersion: Int,
        startMillis: Int64,
        endMillis: Int64,
        distanceMeters: Double,
        durationMillis: Int64,
        movingMillis: Int64,
        averageMovingSpeedMps: Double? = nil,
        averageSpeedMps: Double? = nil,
        maxSpeedMps: Double? = nil,
        elevation: ElevationStats = ElevationStats(source: .none),
        stops: [Stop] = [],
        curves: CurveStats = CurveStats(),
        maxLeanRightDegrees: Double? = nil,
        maxLeanLeftDegrees: Double? = nil,
        splits: [Split] = [],
        preview: String = "",
        weather: RideWeather? = nil
    ) {
        self.summaryVersion = summaryVersion
        self.startMillis = startMillis
        self.endMillis = endMillis
        self.distanceMeters = distanceMeters
        self.durationMillis = durationMillis
        self.movingMillis = movingMillis
        self.averageMovingSpeedMps = averageMovingSpeedMps
        self.averageSpeedMps = averageSpeedMps
        self.maxSpeedMps = maxSpeedMps
        self.elevation = elevation
        self.stops = stops
        self.curves = curves
        self.maxLeanRightDegrees = maxLeanRightDegrees
        self.maxLeanLeftDegrees = maxLeanLeftDegrees
        self.splits = splits
        self.preview = preview
        self.weather = weather
    }
}

extension RideSummary: Codable {

    private enum CodingKeys: String, CodingKey {
        case summaryVersion, startMillis, endMillis, distanceMeters, durationMillis, movingMillis
        case averageMovingSpeedMps, averageSpeedMps, maxSpeedMps, elevation, stops, curves
        case maxLeanRightDegrees, maxLeanLeftDegrees, splits, preview, weather
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            summaryVersion: try container.decode(Int.self, forKey: .summaryVersion),
            startMillis: try container.decode(Int64.self, forKey: .startMillis),
            endMillis: try container.decode(Int64.self, forKey: .endMillis),
            distanceMeters: try container.decode(Double.self, forKey: .distanceMeters),
            durationMillis: try container.decode(Int64.self, forKey: .durationMillis),
            movingMillis: try container.decode(Int64.self, forKey: .movingMillis),
            averageMovingSpeedMps: try container.decodeIfPresent(Double.self, forKey: .averageMovingSpeedMps),
            averageSpeedMps: try container.decodeIfPresent(Double.self, forKey: .averageSpeedMps),
            maxSpeedMps: try container.decodeIfPresent(Double.self, forKey: .maxSpeedMps),
            elevation: try container.decodeIfPresent(ElevationStats.self, forKey: .elevation)
                ?? ElevationStats(source: .none),
            stops: try container.decodeIfPresent([Stop].self, forKey: .stops) ?? [],
            curves: try container.decodeIfPresent(CurveStats.self, forKey: .curves) ?? CurveStats(),
            maxLeanRightDegrees: try container.decodeIfPresent(Double.self, forKey: .maxLeanRightDegrees),
            maxLeanLeftDegrees: try container.decodeIfPresent(Double.self, forKey: .maxLeanLeftDegrees),
            splits: try container.decodeIfPresent([Split].self, forKey: .splits) ?? [],
            preview: try container.decodeIfPresent(String.self, forKey: .preview) ?? "",
            weather: try container.decodeIfPresent(RideWeather.self, forKey: .weather)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(summaryVersion, forKey: .summaryVersion)
        try container.encode(startMillis, forKey: .startMillis)
        try container.encode(endMillis, forKey: .endMillis)
        try container.encode(distanceMeters, forKey: .distanceMeters)
        try container.encode(durationMillis, forKey: .durationMillis)
        try container.encode(movingMillis, forKey: .movingMillis)
        try container.encodeIfPresent(averageMovingSpeedMps, forKey: .averageMovingSpeedMps)
        try container.encodeIfPresent(averageSpeedMps, forKey: .averageSpeedMps)
        try container.encodeIfPresent(maxSpeedMps, forKey: .maxSpeedMps)
        if elevation != ElevationStats(source: .none) { try container.encode(elevation, forKey: .elevation) }
        if !stops.isEmpty { try container.encode(stops, forKey: .stops) }
        if curves != CurveStats() { try container.encode(curves, forKey: .curves) }
        try container.encodeIfPresent(maxLeanRightDegrees, forKey: .maxLeanRightDegrees)
        try container.encodeIfPresent(maxLeanLeftDegrees, forKey: .maxLeanLeftDegrees)
        if !splits.isEmpty { try container.encode(splits, forKey: .splits) }
        if !preview.isEmpty { try container.encode(preview, forKey: .preview) }
        try container.encodeIfPresent(weather, forKey: .weather)
    }
}
