// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Maps a WMO weather code, the vocabulary the forecast service answers in, to an icon family and
/// a caption.
///
/// ``WeatherConditionType/clear`` is unreachable on purpose: it is the night-time clear sky, and
/// day and night are not modelled, so a clear sky is always ``WeatherConditionType/sunny``.
public enum WmoConditionMapper {

    public static func map(_ code: Int) -> WmoCondition {
        switch code {
        case 0: return WmoCondition(type: .sunny, caption: .clear)
        case 1: return WmoCondition(type: .sunAndCloud, caption: .mainlyClear)
        case 2: return WmoCondition(type: .sunAndCloud, caption: .partlyCloudy)
        case 3: return WmoCondition(type: .cloudy, caption: .overcast)
        case 45: return WmoCondition(type: .fog, caption: .fog)
        case 48: return WmoCondition(type: .fog, caption: .rimeFog)
        case 51, 53, 55: return WmoCondition(type: .rain, caption: .drizzle)
        case 56, 57: return WmoCondition(type: .rain, caption: .freezingDrizzle)
        case 61, 63, 65: return WmoCondition(type: .rain, caption: .rain)
        case 66, 67: return WmoCondition(type: .rain, caption: .freezingRain)
        case 71, 73, 75: return WmoCondition(type: .snow, caption: .snow)
        case 77: return WmoCondition(type: .snow, caption: .snowGrains)
        case 80, 81, 82: return WmoCondition(type: .rain, caption: .rainShowers)
        case 85, 86: return WmoCondition(type: .snow, caption: .snowShowers)
        case 95: return WmoCondition(type: .storm, caption: .thunderstorm)
        case 96, 99: return WmoCondition(type: .storm, caption: .thunderstormWithHail)
        default: return WmoCondition(type: .unknown, caption: .unknown)
        }
    }
}
