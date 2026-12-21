// SPDX-License-Identifier: GPL-3.0-or-later

extension WeatherPageCondition {

    /// The icon the carousel entry paints. The dash, not the source, decides it; a sky it cannot
    /// name is painted clear.
    public var iconId: IconId {
        switch self {
        case .sunny: return .weatherSunny
        case .clear: return .weatherClear
        case .cloudy: return .weatherCloudy
        case .sunAndCloud: return .weatherSunAndCloud
        case .rain: return .weatherRain
        case .storm: return .weatherStorm
        case .snow: return .weatherSnow
        case .fog: return .weatherFog
        case .unknown: return .weatherClear
        }
    }
}
