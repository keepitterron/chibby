// SPDX-License-Identifier: GPL-3.0-or-later

/// Turns a named dash line into the words the rider reads.
public protocol ClusterTextResolver: Sendable {

    /// The line, in the rider's language. Never empty: every token has a string.
    func resolve(_ token: ClusterToken) -> String
}

/// A resolver from a closure, for tests and for a quick override.
public struct ClusterText: ClusterTextResolver {

    private let body: @Sendable (ClusterToken) -> String

    public init(_ body: @escaping @Sendable (ClusterToken) -> String) {
        self.body = body
    }

    public func resolve(_ token: ClusterToken) -> String {
        body(token)
    }
}

/// The built-in English copy of the dash.
///
/// Exhaustive and without a default branch: a token added to the engine does not compile until it
/// has its English line. Every line fits its token's ``TextBudget``.
public struct EnglishClusterText: ClusterTextResolver {

    public init() {}

    public func resolve(_ token: ClusterToken) -> String {
        switch token {
        case .headerWeather: return "Weather"
        case .headerMusic: return "Music"
        case .headerPlaylists: return "Playlists"
        case .headerVolume: return "Volume"
        case .emptyData: return "No Data"
        case .musicPlaying: return "Playing"
        case .musicPaused: return "Paused"
        case .positionOf: return "of"
        case .volumeMute: return "Mute"
        }
    }

    /// The English caption of a WMO weather condition, keyed by the camel-cased caption name
    /// (`clear`, `mainlyClear`, `partlyCloudy`, `overcast`, `fog`, `rimeFog`, `drizzle`,
    /// `freezingDrizzle`, `rain`, `freezingRain`, `snow`, `snowGrains`, `rainShowers`,
    /// `snowShowers`, `thunderstorm`, `thunderstormWithHail`, `unknown`). An unknown name reads as
    /// `Unknown`, which is also what the condition catalogue calls a reading it cannot name.
    public static func weatherCaption(_ name: String) -> String {
        weatherCaptions[name] ?? "Unknown"
    }

    /// The seventeen captions, by name.
    public static let weatherCaptions: [String: String] = [
        "clear": "Clear",
        "mainlyClear": "Mainly clear",
        "partlyCloudy": "Partly cloudy",
        "overcast": "Overcast",
        "fog": "Fog",
        "rimeFog": "Rime fog",
        "drizzle": "Drizzle",
        "freezingDrizzle": "Freezing drizzle",
        "rain": "Rain",
        "freezingRain": "Freezing rain",
        "snow": "Snow",
        "snowGrains": "Snow grains",
        "rainShowers": "Rain showers",
        "snowShowers": "Snow showers",
        "thunderstorm": "Thunderstorm",
        "thunderstormWithHail": "Thunderstorm with hail",
        "unknown": "Unknown",
    ]
}
