// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// One position fix as the receiver measured it. Every optional field is `nil` when the receiver
/// did not report it: an absent value is never written as zero.
public struct Fix: Equatable, Hashable, Sendable {

    /// When the position was measured, in epoch milliseconds.
    public var timeMillis: Int64
    public var latitude: Double
    public var longitude: Double
    public var altitudeMeters: Double?

    /// `true` when ``altitudeMeters`` is above mean sea level; `false` means above the WGS84
    /// ellipsoid.
    public var altitudeIsMsl: Bool

    /// Doppler speed from the receiver, not derived from positions.
    public var speedMps: Double?

    /// Direction of travel, clockwise from north.
    public var bearingDegrees: Double?
    public var horizontalAccuracyMeters: Double?
    public var verticalAccuracyMeters: Double?
    public var satellites: Int?
    public var pressureHpa: Double?

    public init(
        timeMillis: Int64,
        latitude: Double,
        longitude: Double,
        altitudeMeters: Double? = nil,
        altitudeIsMsl: Bool = false,
        speedMps: Double? = nil,
        bearingDegrees: Double? = nil,
        horizontalAccuracyMeters: Double? = nil,
        verticalAccuracyMeters: Double? = nil,
        satellites: Int? = nil,
        pressureHpa: Double? = nil
    ) {
        self.timeMillis = timeMillis
        self.latitude = latitude
        self.longitude = longitude
        self.altitudeMeters = altitudeMeters
        self.altitudeIsMsl = altitudeIsMsl
        self.speedMps = speedMps
        self.bearingDegrees = bearingDegrees
        self.horizontalAccuracyMeters = horizontalAccuracyMeters
        self.verticalAccuracyMeters = verticalAccuracyMeters
        self.satellites = satellites
        self.pressureHpa = pressureHpa
    }

    public var position: LatLon { LatLon(latitude: latitude, longitude: longitude) }
}
