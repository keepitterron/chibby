// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The scale temperatures are requested and shown in.
public enum TemperatureUnit: String, CaseIterable, Codable, Sendable {
    case celsius = "CELSIUS"
    case fahrenheit = "FAHRENHEIT"

    /// The unit sign as shown after the number.
    public var symbol: String {
        switch self {
        case .celsius: return "°C"
        case .fahrenheit: return "°F"
        }
    }

    /// The `temperature_unit` query parameter the forecast service takes.
    public var apiValue: String {
        switch self {
        case .celsius: return "celsius"
        case .fahrenheit: return "fahrenheit"
        }
    }

    /// With nothing chosen: Fahrenheit for the United States and Celsius everywhere else, from the
    /// country code uppercased.
    public static func resolve(chosen: TemperatureUnit?, country: String) -> TemperatureUnit {
        if let chosen { return chosen }
        return fahrenheitCountries.contains(country.uppercased()) ? .fahrenheit : .celsius
    }

    private static let fahrenheitCountries: Set<String> = ["US"]
}
