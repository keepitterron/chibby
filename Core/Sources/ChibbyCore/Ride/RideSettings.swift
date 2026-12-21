// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A circle whose fixes are recorded but never exported.
public struct PrivateZone: Equatable, Hashable, Codable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var radiusMeters: Int

    public init(latitude: Double, longitude: Double, radiusMeters: Int) {
        self.latitude = latitude
        self.longitude = longitude
        self.radiusMeters = radiusMeters
    }
}

/// How long a ride is kept. Favourites never expire. Its raw values are the stored spelling.
public enum RideRetention: String, CaseIterable, Codable, Sendable {
    case forever = "FOREVER"
    case oneYear = "ONE_YEAR"
    case twoYears = "TWO_YEARS"

    /// `nil` for a ride that is kept forever.
    public var days: Int64? {
        switch self {
        case .forever: return nil
        case .oneYear: return 365
        case .twoYears: return 730
        }
    }
}

/// The ride log. On by default, kept forever, exported whole unless the rider says otherwise.
///
/// Decoding gives a missing field its default.
public struct RideSettings: Equatable, Hashable, Codable, Sendable {
    public var enabled: Bool
    public var gnssMode: RideGnssMode

    /// A stop shorter than this continues the same ride. Used between 0, which never joins, and 60.
    public var mergeWindowMinutes: Int

    /// Applied when the app submits ``RideCommand/applyRetention(_:nowMillis:)``.
    public var retention: RideRetention

    /// How much of both ends of every segment an export hides.
    public var exportTrimMeters: Int
    public var privateZones: [PrivateZone]

    public init(
        enabled: Bool = true,
        gnssMode: RideGnssMode = .balanced,
        mergeWindowMinutes: Int = 15,
        retention: RideRetention = .forever,
        exportTrimMeters: Int = 0,
        privateZones: [PrivateZone] = []
    ) {
        self.enabled = enabled
        self.gnssMode = gnssMode
        self.mergeWindowMinutes = mergeWindowMinutes
        self.retention = retention
        self.exportTrimMeters = exportTrimMeters
        self.privateZones = privateZones
    }

    public var mergeWindowMillis: Int64 { Int64(min(max(mergeWindowMinutes, 0), 60)) * 60_000 }

    private enum CodingKeys: String, CodingKey {
        case enabled, gnssMode, mergeWindowMinutes, retention, exportTrimMeters, privateZones
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = RideSettings()
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? defaults.enabled
        gnssMode = try container.decodeIfPresent(RideGnssMode.self, forKey: .gnssMode) ?? defaults.gnssMode
        mergeWindowMinutes = try container.decodeIfPresent(Int.self, forKey: .mergeWindowMinutes)
            ?? defaults.mergeWindowMinutes
        retention = try container.decodeIfPresent(RideRetention.self, forKey: .retention) ?? defaults.retention
        exportTrimMeters = try container.decodeIfPresent(Int.self, forKey: .exportTrimMeters)
            ?? defaults.exportTrimMeters
        privateZones = try container.decodeIfPresent([PrivateZone].self, forKey: .privateZones)
            ?? defaults.privateZones
    }
}
