// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

public struct Split: Equatable, Hashable, Codable, Sendable {

    /// Counted from 1.
    public let index: Int
    public let distanceMeters: Double
    public let durationMillis: Int64

    /// `nil` unless every fix of the ride carries an altitude.
    public let elevationDeltaMeters: Double?

    /// The moment the split's last metre was ridden: a stop that started before it is in it or an
    /// earlier one.
    public let endMillis: Int64

    public init(
        index: Int,
        distanceMeters: Double,
        durationMillis: Int64,
        elevationDeltaMeters: Double? = nil,
        endMillis: Int64 = 0
    ) {
        self.index = index
        self.distanceMeters = distanceMeters
        self.durationMillis = durationMillis
        self.elevationDeltaMeters = elevationDeltaMeters
        self.endMillis = endMillis
    }

    private enum CodingKeys: String, CodingKey {
        case index, distanceMeters, durationMillis, elevationDeltaMeters, endMillis
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        index = try container.decode(Int.self, forKey: .index)
        distanceMeters = try container.decode(Double.self, forKey: .distanceMeters)
        durationMillis = try container.decode(Int64.self, forKey: .durationMillis)
        elevationDeltaMeters = try container.decodeIfPresent(Double.self, forKey: .elevationDeltaMeters)
        endMillis = try container.decodeIfPresent(Int64.self, forKey: .endMillis) ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(index, forKey: .index)
        try container.encode(distanceMeters, forKey: .distanceMeters)
        try container.encode(durationMillis, forKey: .durationMillis)
        try container.encodeIfPresent(elevationDeltaMeters, forKey: .elevationDeltaMeters)
        if endMillis != 0 { try container.encode(endMillis, forKey: .endMillis) }
    }
}

/// Per-kilometre table: time and climb for each full kilometre, plus the remainder. Ignition-off
/// time is in none.
public enum Splits {

    public static let splitMeters = 1_000.0
    private static let minPartialMeters = 0.5

    public static func of(_ segments: [[Fix]]) -> [Split] {
        let fixes = segments.flatMap { $0 }
        guard fixes.count >= 2, let first = fixes.first, let last = fixes.last else { return [] }
        let withAltitude = fixes.allSatisfy { $0.altitudeMeters != nil }
        var splits: [Split] = []
        var distance = 0.0
        var millis = 0.0
        var startAltitude = first.altitudeMeters

        func emit(_ meters: Double, endAltitude: Double?, endMillis: Int64) {
            var delta: Double?
            if withAltitude, let startAltitude, let endAltitude { delta = endAltitude - startAltitude }
            splits.append(Split(
                index: splits.count + 1,
                distanceMeters: meters,
                durationMillis: RideRounding.int64(millis),
                elevationDeltaMeters: delta,
                endMillis: endMillis
            ))
            startAltitude = endAltitude
            distance = 0
            millis = 0
        }

        for segment in segments {
            for (a, b) in zip(segment, segment.dropFirst()) {
                let legMeters = Distance.legMeters(a, b)
                let legMillis = Double(b.timeMillis - a.timeMillis)
                if legMeters <= 0 {
                    millis += legMillis
                    continue
                }
                var walked = 0.0
                while distance + (legMeters - walked) >= splitMeters {
                    let need = splitMeters - distance
                    walked += need
                    millis += legMillis * need / legMeters
                    emit(
                        splitMeters,
                        endAltitude: interpolate(a, b, walked / legMeters),
                        endMillis: a.timeMillis + RideRounding.int64(legMillis * walked / legMeters)
                    )
                }
                distance += legMeters - walked
                millis += legMillis * (legMeters - walked) / legMeters
            }
        }
        if distance >= minPartialMeters {
            emit(distance, endAltitude: last.altitudeMeters, endMillis: last.timeMillis)
        }
        return splits
    }

    private static func interpolate(_ a: Fix, _ b: Fix, _ fraction: Double) -> Double? {
        guard let from = a.altitudeMeters, let to = b.altitudeMeters else { return nil }
        return from + (to - from) * fraction
    }
}
