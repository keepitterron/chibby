// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Which of the hours the response carries are worth saying out loud.
///
/// Three slots, three hours apart, and both numbers are decisions rather than accidents: each
/// spoken line lasts about four seconds, and nine hours ahead covers the way back from an
/// afternoon ride. Fewer than `count` is a valid answer and not a failure: at the end of the
/// requested window there is simply nothing further to say.
///
/// Pure, so that what is said is decided where a test can reach it and not inside the fetch.
///
/// - Parameter nowMillis: the instant the selection is made from. The first slot is the first one
///   at least `stepHours` away from it, and every later slot is `stepHours` past the one before,
///   so the spacing holds whatever the response's own granularity turns out to be.
func selectForecastSegments(
    _ samples: [HourlySample],
    nowMillis: Int64,
    stepHours: Int = 3,
    count: Int = 3
) -> [WeatherForecastSegment] {
    if samples.isEmpty || stepHours <= 0 || count <= 0 { return [] }

    let step = Int64(stepHours) * millisPerHour
    var chosen: [HourlySample] = []
    // The response starts at midnight whatever time it is asked, so most of what it carries is
    // already gone: the first slot worth saying is the first one a whole step away from now.
    var nextWanted = nowMillis + step

    for sample in samples.sorted(by: { $0.epochSeconds < $1.epochSeconds }) {
        if chosen.count == count { break }
        let at = sample.epochSeconds * millisPerSecond
        if at >= nextWanted {
            chosen.append(sample)
            nextWanted = at + step
        }
    }

    return chosen.map { sample in
        WeatherForecastSegment(
            timestamp: sample.epochSeconds * millisPerSecond,
            temperature: sample.temperature,
            caption: sample.condition.caption,
            type: sample.condition.type
        )
    }
}

private let millisPerSecond: Int64 = 1_000
private let millisPerHour: Int64 = 3_600_000
