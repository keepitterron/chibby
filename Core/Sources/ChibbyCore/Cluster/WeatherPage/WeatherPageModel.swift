// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The nine kinds of sky the dash has an icon for.
///
/// Raw values are the camel-cased names of the condition catalogue, so a reading's condition maps
/// over by name.
public enum WeatherPageCondition: String, CaseIterable, Sendable {
    case sunny
    case clear
    case cloudy
    case sunAndCloud
    case rain
    case storm
    case snow
    case fog
    case unknown
}

/// One slot of the forecast: when, how warm and what sky.
public struct WeatherPageSlot: Equatable, Sendable {
    public var time: Date
    public var temperature: Int
    public var condition: WeatherPageCondition

    public init(time: Date, temperature: Int, condition: WeatherPageCondition) {
        self.time = time
        self.temperature = temperature
        self.condition = condition
    }
}

/// Exactly what the weather pages paint and script: a reading, already worded.
public struct WeatherPageModel: Equatable, Sendable {

    /// Where the reading was taken; empty when the place could not be named.
    public var locationName: String

    /// Whole degrees, in ``temperatureUnit``.
    public var temperature: Int

    /// The unit symbol painted after the number, e.g. `°C`.
    public var temperatureUnit: String

    /// What the sky is called, in the rider's language, e.g. `Partly cloudy`.
    public var caption: String

    /// Which icon the carousel entry paints.
    public var condition: WeatherPageCondition

    /// The next few hours; empty is a valid reading.
    public var hourly: [WeatherPageSlot]

    public init(
        locationName: String,
        temperature: Int,
        temperatureUnit: String = "°C",
        caption: String,
        condition: WeatherPageCondition,
        hourly: [WeatherPageSlot] = []
    ) {
        self.locationName = locationName
        self.temperature = temperature
        self.temperatureUnit = temperatureUnit
        self.caption = caption
        self.condition = condition
        self.hourly = hourly
    }

    /// Temperature and unit as the dash writes them, e.g. `21°C`.
    public var temperatureText: String {
        "\(temperature)\(temperatureUnit)"
    }
}

/// Where the weather pages read the current reading from, and where `SELECT` asks for a fresh one.
public protocol WeatherPageSource: AnyObject, Sendable {

    /// The latest reading, or `nil` before the first one.
    var currentWeather: WeatherPageModel? { get }

    /// Asks for a fresh reading. Debouncing is the source's business.
    func refresh()

    /// A tick for every new reading. The default never ticks; without it, call
    /// ``DashEngine/invalidate()`` when a reading arrives.
    func changes() -> AsyncStream<Void>
}

extension WeatherPageSource {
    public func changes() -> AsyncStream<Void> {
        AsyncStream { $0.finish() }
    }
}
