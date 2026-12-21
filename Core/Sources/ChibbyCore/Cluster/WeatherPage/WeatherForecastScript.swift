// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// One line of the forecast as it is told to the rider.
public enum WeatherForecastLine: Equatable, Sendable {

    /// "The weather in Vigo."
    case locality(String)

    /// "Now, partly cloudy, 21 degrees." A line of its own, because a forecast line would say
    /// "in 0 hours".
    case current(condition: WeatherPageCondition, temperature: Int)

    /// "In 3 hours, rain, 18 degrees."
    case slot(hoursFromNow: Int, condition: WeatherPageCondition, temperature: Int)
}

/// What the weather page tells: the locality, the reading in front of the rider and one line per
/// forecast slot. Pure: what is decided here is what is told, in which order, and what is left out.
public enum WeatherForecastScript {

    /// The script for `model` as of `now`.
    ///
    /// The hour of each line is counted from `now` and not from when the reading was fetched: a
    /// cached reading restored an hour later says one hour less, because that is the truth. A slot
    /// that has already gone by is left out, and so is the locality when it is empty — "the weather
    /// in" on its own is worse than nothing.
    public static func lines(for model: WeatherPageModel?, now: Date) -> [WeatherForecastLine] {
        guard let model else { return [] }
        var script: [WeatherForecastLine] = []
        if !model.locationName.isEmpty {
            script.append(.locality(model.locationName))
        }
        script.append(.current(condition: model.condition, temperature: model.temperature))
        for slot in model.hourly {
            let hours = hoursFromNow(slot.time, now: now)
            if hours <= 0 { continue }
            script.append(.slot(hoursFromNow: hours, condition: slot.condition, temperature: slot.temperature))
        }
        return script
    }

    /// Rounded half up, because a slot two hours and fifty-eight minutes out is three hours out to a
    /// rider.
    static func hoursFromNow(_ time: Date, now: Date) -> Int {
        Int((time.timeIntervalSince(now) / 3600 + 0.5).rounded(.down))
    }
}
