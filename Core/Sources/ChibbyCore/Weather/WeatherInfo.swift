// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The icon family of a forecast. Its raw values are the stored spelling.
public enum WeatherConditionType: String, CaseIterable, Codable, Sendable {
    case sunny = "SUNNY"
    case clear = "CLEAR"
    case cloudy = "CLOUDY"
    case sunAndCloud = "SUN_AND_CLOUD"
    case rain = "RAIN"
    case storm = "STORM"
    case snow = "SNOW"
    case fog = "FOG"
    case unknown = "UNKNOWN"
}

/// The seventeen things the forecast can be called, named rather than written, so that a stored
/// reading carries a token and gets a language only when it is shown.
///
/// This is its own enum and not ``WeatherConditionType``: nine icon families collapse seventeen
/// captions (`rain` and `rainShowers` are both ``WeatherConditionType/rain``), so choosing the
/// wording over the icon family would change what is said and not just the language it is said in.
/// The raw values are the stored spelling, so reordering or renaming cases is safe and changing a
/// raw value is not.
public enum WmoCaption: String, CaseIterable, Codable, Sendable {
    case clear = "CLEAR"
    case mainlyClear = "MAINLY_CLEAR"
    case partlyCloudy = "PARTLY_CLOUDY"
    case overcast = "OVERCAST"
    case fog = "FOG"
    case rimeFog = "RIME_FOG"
    case drizzle = "DRIZZLE"
    case freezingDrizzle = "FREEZING_DRIZZLE"
    case rain = "RAIN"
    case freezingRain = "FREEZING_RAIN"
    case snow = "SNOW"
    case snowGrains = "SNOW_GRAINS"
    case rainShowers = "RAIN_SHOWERS"
    case snowShowers = "SNOW_SHOWERS"
    case thunderstorm = "THUNDERSTORM"
    case thunderstormWithHail = "THUNDERSTORM_WITH_HAIL"

    /// Also what a reading stored before captions existed comes back as.
    case unknown = "UNKNOWN"
}

/// An icon family and a caption.
public struct WmoCondition: Equatable, Hashable, Sendable {
    public let type: WeatherConditionType
    public let caption: WmoCaption

    public init(type: WeatherConditionType, caption: WmoCaption) {
        self.type = type
        self.caption = caption
    }
}

/// One slot of the forecast. `timestamp` is epoch milliseconds.
///
/// Stored readings from older versions decode: a missing field takes its default, and a field
/// holding its default is not written out.
public struct WeatherForecastSegment: Equatable, Hashable, Codable, Sendable {
    public let timestamp: Int64
    public let temperature: Int

    /// Read and never written: the English sentence older versions stored, kept so a stored slot
    /// still decodes.
    public let condition: String

    /// What the sky is called; it gets a language only when shown.
    public let caption: WmoCaption
    public let type: WeatherConditionType

    public init(
        timestamp: Int64,
        temperature: Int,
        condition: String = "",
        caption: WmoCaption = .unknown,
        type: WeatherConditionType = .sunny
    ) {
        self.timestamp = timestamp
        self.temperature = temperature
        self.condition = condition
        self.caption = caption
        self.type = type
    }

    private enum CodingKeys: String, CodingKey {
        case timestamp, temperature, condition, caption, type
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        timestamp = try container.decode(Int64.self, forKey: .timestamp)
        temperature = try container.decode(Int.self, forKey: .temperature)
        condition = try container.decodeIfPresent(String.self, forKey: .condition) ?? ""
        caption = try container.decodeIfPresent(WmoCaption.self, forKey: .caption) ?? .unknown
        type = try container.decodeIfPresent(WeatherConditionType.self, forKey: .type) ?? .sunny
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(timestamp, forKey: .timestamp)
        try container.encode(temperature, forKey: .temperature)
        if !condition.isEmpty { try container.encode(condition, forKey: .condition) }
        if caption != .unknown { try container.encode(caption, forKey: .caption) }
        if type != .sunny { try container.encode(type, forKey: .type) }
    }
}

/// One weather reading: the last good one outlives the process, so its stored shape is a
/// compatibility contract.
///
/// Decoding tolerates every older shape: a missing field takes its default, an unknown key is
/// ignored. Encoding leaves out every field that holds its default, so a stored reading is as lean
/// as the oldest one.
public struct WeatherInfo: Equatable, Hashable, Codable, Sendable {
    public let locationName: String
    public let temperature: Int
    public let temperatureUnit: String

    /// Read and never written: the English sentence older versions stored, kept so a reading
    /// already on disk still decodes.
    public let condition: String

    /// What the sky is called, named rather than written: it goes to disk as a token and gets a
    /// language only when shown.
    public let caption: WmoCaption
    public let type: WeatherConditionType

    /// The next few hours. Empty is a valid reading and not a missing one: a reading stored before
    /// this field existed loads with it empty.
    public let hourly: [WeatherForecastSegment]

    /// When the reading was taken, in epoch milliseconds.
    public let timestamp: Int64

    /// Where the reading was taken; `nil` in a reading stored before it was saved.
    public let latitude: Double?
    public let longitude: Double?

    public init(
        locationName: String,
        temperature: Int,
        temperatureUnit: String = "°C",
        condition: String = "",
        caption: WmoCaption = .unknown,
        type: WeatherConditionType = .sunny,
        hourly: [WeatherForecastSegment] = [],
        timestamp: Int64 = WeatherInfo.currentMillis(),
        latitude: Double? = nil,
        longitude: Double? = nil
    ) {
        self.locationName = locationName
        self.temperature = temperature
        self.temperatureUnit = temperatureUnit
        self.condition = condition
        self.caption = caption
        self.type = type
        self.hourly = hourly
        self.timestamp = timestamp
        self.latitude = latitude
        self.longitude = longitude
    }

    /// The wall clock as epoch milliseconds.
    public static func currentMillis() -> Int64 {
        Int64((Date().timeIntervalSince1970 * 1000).rounded(.down))
    }

    private enum CodingKeys: String, CodingKey {
        case locationName, temperature, temperatureUnit, condition, caption, type, hourly
        case timestamp, latitude, longitude
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        locationName = try container.decode(String.self, forKey: .locationName)
        temperature = try container.decode(Int.self, forKey: .temperature)
        temperatureUnit = try container.decodeIfPresent(String.self, forKey: .temperatureUnit) ?? "°C"
        condition = try container.decodeIfPresent(String.self, forKey: .condition) ?? ""
        caption = try container.decodeIfPresent(WmoCaption.self, forKey: .caption) ?? .unknown
        type = try container.decodeIfPresent(WeatherConditionType.self, forKey: .type) ?? .sunny
        hourly = try container.decodeIfPresent([WeatherForecastSegment].self, forKey: .hourly) ?? []
        timestamp = try container.decodeIfPresent(Int64.self, forKey: .timestamp) ?? WeatherInfo.currentMillis()
        latitude = try container.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try container.decodeIfPresent(Double.self, forKey: .longitude)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(locationName, forKey: .locationName)
        try container.encode(temperature, forKey: .temperature)
        if temperatureUnit != "°C" { try container.encode(temperatureUnit, forKey: .temperatureUnit) }
        if !condition.isEmpty { try container.encode(condition, forKey: .condition) }
        if caption != .unknown { try container.encode(caption, forKey: .caption) }
        if type != .sunny { try container.encode(type, forKey: .type) }
        if !hourly.isEmpty { try container.encode(hourly, forKey: .hourly) }
        try container.encode(timestamp, forKey: .timestamp)
        try container.encodeIfPresent(latitude, forKey: .latitude)
        try container.encodeIfPresent(longitude, forKey: .longitude)
    }
}
