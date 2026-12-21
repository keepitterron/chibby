// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// What happened, never its content: "incoming call", not who called. Its raw values are the stored
/// spelling.
public enum MarkerKind: String, CaseIterable, Codable, Sendable {
    case callIncoming = "CALL_INCOMING"
    case callAnswered = "CALL_ANSWERED"
    case callOutgoing = "CALL_OUTGOING"
    case messageRead = "MESSAGE_READ"
    case messageSent = "MESSAGE_SENT"
    case navStarted = "NAV_STARTED"
    case navEnded = "NAV_ENDED"
    case musicTrackChanged = "MUSIC_TRACK_CHANGED"
    case linkLost = "LINK_LOST"
    case gnssGap = "GNSS_GAP"

    /// Location was unavailable: the permission is missing or location services are off.
    case gnssDisabled = "GNSS_DISABLED"
    case locationNeedsApp = "LOCATION_NEEDS_APP"
    case lowBattery = "LOW_BATTERY"
}

/// Something that happened during a segment, at the position of the last fix when there was one.
///
/// Stored as one JSON object whose `type` names the case: `marker`, `weather` or `sampling`.
public enum RideEvent: Equatable, Hashable, Sendable {
    case marker(Marker)
    case weather(Weather)
    case samplingChanged(SamplingChanged)

    public struct Marker: Equatable, Hashable, Codable, Sendable {
        public let timeMillis: Int64
        public let latitude: Double?
        public let longitude: Double?
        public let kind: MarkerKind

        public init(timeMillis: Int64, latitude: Double?, longitude: Double?, kind: MarkerKind) {
            self.timeMillis = timeMillis
            self.latitude = latitude
            self.longitude = longitude
            self.kind = kind
        }
    }

    /// A reading the weather source published anyway; no request is ever made for the ride.
    public struct Weather: Equatable, Hashable, Codable, Sendable {
        public let timeMillis: Int64
        public let latitude: Double?
        public let longitude: Double?
        public let celsius: Double
        public let condition: WeatherConditionType
        public let caption: WmoCaption
        public let place: String?

        public init(
            timeMillis: Int64,
            latitude: Double?,
            longitude: Double?,
            celsius: Double,
            condition: WeatherConditionType,
            caption: WmoCaption,
            place: String? = nil
        ) {
            self.timeMillis = timeMillis
            self.latitude = latitude
            self.longitude = longitude
            self.celsius = celsius
            self.condition = condition
            self.caption = caption
            self.place = place
        }
    }

    /// The recorder asked the receiver for something else, so the battery can be attributed.
    public struct SamplingChanged: Equatable, Hashable, Codable, Sendable {
        public let timeMillis: Int64
        public let latitude: Double?
        public let longitude: Double?
        public let request: GnssRequest

        public init(timeMillis: Int64, latitude: Double?, longitude: Double?, request: GnssRequest) {
            self.timeMillis = timeMillis
            self.latitude = latitude
            self.longitude = longitude
            self.request = request
        }
    }

    public var timeMillis: Int64 {
        switch self {
        case .marker(let event): return event.timeMillis
        case .weather(let event): return event.timeMillis
        case .samplingChanged(let event): return event.timeMillis
        }
    }

    public var latitude: Double? {
        switch self {
        case .marker(let event): return event.latitude
        case .weather(let event): return event.latitude
        case .samplingChanged(let event): return event.latitude
        }
    }

    public var longitude: Double? {
        switch self {
        case .marker(let event): return event.longitude
        case .weather(let event): return event.longitude
        case .samplingChanged(let event): return event.longitude
        }
    }
}

extension RideEvent: Codable {

    private enum Kind: String, Codable {
        case marker, weather, sampling
    }

    private enum CodingKeys: String, CodingKey {
        case type
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .marker: self = .marker(try Marker(from: decoder))
        case .weather: self = .weather(try Weather(from: decoder))
        case .sampling: self = .samplingChanged(try SamplingChanged(from: decoder))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .marker(let event):
            try container.encode(Kind.marker, forKey: .type)
            try event.encode(to: encoder)
        case .weather(let event):
            try container.encode(Kind.weather, forKey: .type)
            try event.encode(to: encoder)
        case .samplingChanged(let event):
            try container.encode(Kind.sampling, forKey: .type)
            try event.encode(to: encoder)
        }
    }
}
