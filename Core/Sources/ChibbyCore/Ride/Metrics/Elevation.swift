// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Where the altitude of a ride comes from. Its raw values are the stored spelling.
public enum AltitudeSource: String, Codable, Sendable {
    case barometer = "BAROMETER"
    case gnss = "GNSS"
    case none = "NONE"
}

public struct GainLoss: Equatable, Sendable {
    public let gainMeters: Double
    public let lossMeters: Double

    public init(gainMeters: Double, lossMeters: Double) {
        self.gainMeters = gainMeters
        self.lossMeters = lossMeters
    }
}

public struct ElevationStats: Equatable, Hashable, Codable, Sendable {
    public let source: AltitudeSource
    public let gainMeters: Double?
    public let lossMeters: Double?
    public let minMeters: Double?
    public let maxMeters: Double?

    public init(
        source: AltitudeSource,
        gainMeters: Double? = nil,
        lossMeters: Double? = nil,
        minMeters: Double? = nil,
        maxMeters: Double? = nil
    ) {
        self.source = source
        self.gainMeters = gainMeters
        self.lossMeters = lossMeters
        self.minMeters = minMeters
        self.maxMeters = maxMeters
    }
}

/// One point of the altitude profile.
public struct AltitudeSample: Equatable, Sendable {
    public let timeMillis: Int64
    public let meters: Double

    public init(timeMillis: Int64, meters: Double) {
        self.timeMillis = timeMillis
        self.meters = meters
    }
}

public enum Elevation {

    public static let barometerThresholdMeters = 2.0
    public static let gnssThresholdMeters = 5.0
    public static let barometerShare = 0.8
    public static let anchorWindowMillis: Int64 = 60_000
    public static let anchorMaxVerticalAccuracyMeters = 10.0
    public static let spikeHalfWindowMillis: Int64 = 2_000

    /// Pressure at speed swings by metres for seconds: twenty seconds of context settle it.
    public static let smoothingHalfWindowMillis: Int64 = 10_000
    private static let seaLevelHpa = 1_013.25

    /// Barometer when at least four fixes in five carry a pressure, GNSS otherwise, smoothed by time
    /// (a short median for spikes, then a mean for swings), then counted with hysteresis.
    public static func of(_ fixes: [Fix]) -> ElevationStats {
        let (source, samples) = series(fixes)
        let meters = samples.map(\.meters)
        guard source != .none, let lowest = meters.min(), let highest = meters.max() else {
            return ElevationStats(source: .none)
        }
        let threshold = source == .barometer ? barometerThresholdMeters : gnssThresholdMeters
        let climb = accumulate(meters, threshold: threshold)
        return ElevationStats(
            source: source,
            gainMeters: climb.gainMeters,
            lossMeters: climb.lossMeters,
            minMeters: lowest,
            maxMeters: highest
        )
    }

    /// One anchor; a rise or a drop of at least `threshold` from it counts and moves the anchor.
    public static func accumulate(_ series: [Double], threshold: Double) -> GainLoss {
        guard var anchor = series.first else { return GainLoss(gainMeters: 0, lossMeters: 0) }
        var gain = 0.0
        var loss = 0.0
        for altitude in series.dropFirst() {
            if altitude - anchor >= threshold {
                gain += altitude - anchor
                anchor = altitude
            } else if anchor - altitude >= threshold {
                loss += anchor - altitude
                anchor = altitude
            }
        }
        return GainLoss(gainMeters: gain, lossMeters: loss)
    }

    /// The smoothed altitude the climb is counted on, with the time of each sample: what a chart
    /// should draw.
    public static func series(_ fixes: [Fix]) -> (source: AltitudeSource, samples: [AltitudeSample]) {
        let pressures = fixes.compactMap { fix in fix.pressureHpa.map { (fix: fix, hpa: $0) } }
        let source: AltitudeSource
        let times: [Int64]
        let altitudes: [Double]
        if !fixes.isEmpty, Double(pressures.count) >= barometerShare * Double(fixes.count) {
            source = .barometer
            times = pressures.map(\.fix.timeMillis)
            altitudes = barometricSeries(pressures)
        } else if fixes.contains(where: { $0.altitudeMeters != nil }) {
            // One reference only: sea level when the receiver gives it, else the ellipsoid. Mixing
            // them steps by the geoid height (~50 m in Spain) every time the receiver flips.
            let msl = fixes.contains { $0.altitudeMeters != nil && $0.altitudeIsMsl }
            let used = fixes.filter { $0.altitudeIsMsl == msl && $0.altitudeMeters != nil }
            source = .gnss
            times = used.map(\.timeMillis)
            altitudes = used.compactMap(\.altitudeMeters)
        } else {
            return (.none, [])
        }
        let smoothed = meanOverTime(times, medianOverTime(times, altitudes))
        return (source, zip(times, smoothed).map { AltitudeSample(timeMillis: $0, meters: $1) })
    }

    /// Centred median over `halfWindowMillis` each side, by time: a lone spike goes. `times` and
    /// `series` have one element per sample.
    public static func medianOverTime(
        _ times: [Int64],
        _ series: [Double],
        halfWindowMillis: Int64 = spikeHalfWindowMillis
    ) -> [Double] {
        windows(times, halfWindowMillis).map { median(Array(series[$0])) }
    }

    /// Centred mean over `halfWindowMillis` each side, by time: a swing back and forth averages out.
    /// `times` and `series` have one element per sample.
    public static func meanOverTime(
        _ times: [Int64],
        _ series: [Double],
        halfWindowMillis: Int64 = smoothingHalfWindowMillis
    ) -> [Double] {
        windows(times, halfWindowMillis).map { series[$0].reduce(0, +) / Double($0.count) }
    }

    /// For each sample, the indices within `halfWindowMillis` of it; the edges use what they have.
    private static func windows(_ times: [Int64], _ halfWindowMillis: Int64) -> [ClosedRange<Int>] {
        var from = 0
        var to = 0
        return times.indices.map { i in
            while from < i, times[i] - times[from] > halfWindowMillis { from += 1 }
            if to < i { to = i }
            while to + 1 < times.count, times[to + 1] - times[i] <= halfWindowMillis { to += 1 }
            return from...to
        }
    }

    public static func barometricAltitude(pressureHpa: Double) -> Double {
        44_330 * (1 - pow(pressureHpa / seaLevelHpa, 1 / 5.255))
    }

    /// Relative altitude from pressure, shifted so that its median over the first minute matches the
    /// median sea-level altitude the receiver gave there with a good vertical accuracy. Without such
    /// fixes it stays relative to standard pressure.
    private static func barometricSeries(_ readings: [(fix: Fix, hpa: Double)]) -> [Double] {
        guard let start = readings.first?.fix.timeMillis else { return [] }
        let anchors = readings.compactMap { reading -> (gnss: Double, barometric: Double)? in
            guard reading.fix.timeMillis - start <= anchorWindowMillis,
                  reading.fix.altitudeIsMsl,
                  let altitude = reading.fix.altitudeMeters,
                  let accuracy = reading.fix.verticalAccuracyMeters,
                  accuracy <= anchorMaxVerticalAccuracyMeters else { return nil }
            return (altitude, barometricAltitude(pressureHpa: reading.hpa))
        }
        let offset = anchors.isEmpty ? 0 : median(anchors.map(\.gnss)) - median(anchors.map(\.barometric))
        return readings.map { barometricAltitude(pressureHpa: $0.hpa) + offset }
    }

    private static func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
}
