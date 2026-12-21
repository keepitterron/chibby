// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// One current-weather reading, before it knows where it was taken or who asked for it.
///
/// It is deliberately not a ``WeatherInfo``: the locality comes from the fix and the timestamp
/// from the clock, and neither belongs to the parser.
struct WeatherObservation: Equatable {
    let temperature: Int
    let unitSymbol: String
    let condition: WmoCondition
}

/// One slot of the `hourly` block, before it knows where it was taken.
///
/// `epochSeconds` and not a date: the request asks for `timeformat=unixtime` precisely so that
/// "how far away is this slot" stays a subtraction and no time zone has to be parsed.
struct HourlySample: Equatable {
    let epochSeconds: Int64
    let temperature: Int
    let condition: WmoCondition
}

/// Reads the `current` and `hourly` blocks of an open-meteo forecast response.
///
/// Parsed against the JSON tree rather than a mirror of the whole response: the fields that matter
/// sit several optional blocks deep, and a schema type would turn every field the API adds into a
/// decoding failure.
enum OpenMeteoResponseParser {

    /// `nil` when the body is not a usable current-weather response.
    static func parse(_ body: String) -> WeatherObservation? {
        guard case .object(let root)? = WeatherJSON.parse(body) else { return nil }

        do {
            guard let currentValue = root["current"] else { return nil }
            guard case .object(let current) = currentValue else { return nil }
            guard let temperatureText = try current["temperature_2m"]?.primitiveContent,
                  let temperature = WeatherNumber.double(temperatureText) else { return nil }
            guard let codeText = try current["weather_code"]?.primitiveContent,
                  let code = WeatherNumber.int(codeText) else { return nil }

            // A reading without its units block is still a reading: the scale degrades to a bare
            // degree sign instead of throwing the temperature away.
            var unitSymbol = "°"
            if let unitsValue = root["current_units"] {
                guard case .object(let units) = unitsValue else { return nil }
                if let symbol = try units["temperature_2m"]?.primitiveContent { unitSymbol = symbol }
            }

            guard let rounded = WeatherNumber.roundedToInt(temperature) else { return nil }
            return WeatherObservation(
                temperature: rounded,
                unitSymbol: unitSymbol,
                condition: WmoConditionMapper.map(code)
            )
        } catch {
            return nil
        }
    }

    /// Reads the `hourly` block, which arrives as three arrays walked index by index.
    ///
    /// Empty when there is no usable one, and that is not a failure: a response with only
    /// `current` is still a reading. The arrays are truncated to the shortest of the three instead
    /// of trusted to be equal, and a slot the API has no value for (`null`) costs its own slot and
    /// none of the ones around it. A slot that is an object or an array is structurally broken and
    /// costs the whole block.
    static func parseHourly(_ body: String) -> [HourlySample] {
        guard case .object(let root)? = WeatherJSON.parse(body) else { return [] }
        guard let hourlyValue = root["hourly"], case .object(let hourly) = hourlyValue else { return [] }
        guard case .array(let times)? = hourly["time"],
              case .array(let temperatures)? = hourly["temperature_2m"],
              case .array(let codes)? = hourly["weather_code"] else { return [] }

        var samples: [HourlySample] = []
        do {
            for index in 0..<min(times.count, temperatures.count, codes.count) {
                let timeText = try times[index].primitiveContent
                let temperatureText = try temperatures[index].primitiveContent
                let codeText = try codes[index].primitiveContent
                guard let epochSeconds = WeatherNumber.long(timeText),
                      let temperature = WeatherNumber.double(temperatureText),
                      let code = WeatherNumber.int(codeText) else { continue }
                guard let rounded = WeatherNumber.roundedToInt(temperature) else { return [] }
                samples.append(
                    HourlySample(
                        epochSeconds: epochSeconds,
                        temperature: rounded,
                        condition: WmoConditionMapper.map(code)
                    )
                )
            }
        } catch {
            return []
        }
        return samples
    }
}
