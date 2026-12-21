// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The weather of a ride, from the readings recorded during it. Its places also name the ride.
public struct RideWeather: Equatable, Hashable, Codable, Sendable {
    public let startCelsius: Double
    public let minCelsius: Double
    public let maxCelsius: Double
    public let mostFrequent: WeatherConditionType
    public let startPlace: String?
    public let endPlace: String?

    public init(
        startCelsius: Double,
        minCelsius: Double,
        maxCelsius: Double,
        mostFrequent: WeatherConditionType,
        startPlace: String? = nil,
        endPlace: String? = nil
    ) {
        self.startCelsius = startCelsius
        self.minCelsius = minCelsius
        self.maxCelsius = maxCelsius
        self.mostFrequent = mostFrequent
        self.startPlace = startPlace
        self.endPlace = endPlace
    }

    /// `nil` when no reading was recorded. Conditions seen equally often resolve to the one seen first.
    public init?(events: [RideEvent]) {
        let readings = events.compactMap { event -> RideEvent.Weather? in
            if case .weather(let reading) = event { return reading }
            return nil
        }.sorted { $0.timeMillis < $1.timeMillis }
        guard let first = readings.first else { return nil }

        var counts: [WeatherConditionType: Int] = [:]
        for reading in readings { counts[reading.condition, default: 0] += 1 }
        let highest = counts.values.max()
        let temperatures = readings.map(\.celsius)
        let places = readings.compactMap(\.place).filter { !$0.isBlank }

        self.init(
            startCelsius: first.celsius,
            minCelsius: temperatures.min() ?? first.celsius,
            maxCelsius: temperatures.max() ?? first.celsius,
            mostFrequent: readings.first { counts[$0.condition] == highest }?.condition ?? first.condition,
            startPlace: places.first,
            endPlace: places.last
        )
    }
}

extension String {
    /// Empty, or nothing but white space.
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
}
