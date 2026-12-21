// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Builds the one request the weather makes. open-meteo, because it needs no key and no account.
enum OpenMeteoUrlBuilder {

    static let endpoint = "https://api.open-meteo.com/v1/forecast"

    /// The coordinate is rounded to two decimals, about 1.1 km, before it leaves the phone: exact
    /// enough for weather, and it stops publishing the rider's doorstep.
    ///
    /// Formatted independently of the device locale, because a Spanish or German locale writes
    /// `40,42`, which the API answers 400 to.
    ///
    /// `current` and `hourly` travel in the same request. Two parameters are decisions and not
    /// defaults:
    ///
    /// - `timeformat=unixtime`, because all that is needed from a slot is how many hours away it
    ///   is, and with epochs that is a subtraction.
    /// - `forecast_days=2`, because the last slot spoken is nine hours ahead, and at 23:00 that one
    ///   falls on the next day.
    static func currentWeather(latitude: Double, longitude: Double, unit: TemperatureUnit) -> String {
        let lat = twoDecimals(latitude)
        let lon = twoDecimals(longitude)
        return "\(endpoint)?latitude=\(lat)&longitude=\(lon)" +
            "&current=temperature_2m,weather_code" +
            "&hourly=temperature_2m,weather_code" +
            "&forecast_days=2" +
            "&timeformat=unixtime" +
            "&temperature_unit=\(unit.apiValue)"
    }

    /// `value` with exactly two decimals, locale-independent.
    ///
    /// Rounds half up on the shortest decimal text that reads back as `value`, so `1.005` gives
    /// `1.01`, where rounding the exact binary value would give `1.00`. The sign survives a result
    /// that rounds to zero (`-0.00`). NaN and the infinities spell as `NaN`, `Infinity` and
    /// `-Infinity`.
    static func twoDecimals(_ value: Double) -> String {
        if value.isNaN { return "NaN" }
        if value.isInfinite { return value < 0 ? "-Infinity" : "Infinity" }
        let sign = value.sign == .minus ? "-" : ""

        // `description` of a finite Double is the shortest round-tripping text: `123.456`,
        // `1e-05`, `1.5e+20`.
        let text = "\(abs(value))"
        let parts = text.split(separator: "e", maxSplits: 1, omittingEmptySubsequences: false)
        let exponent = parts.count == 2 ? Int(parts[1]) ?? 0 : 0
        let mantissa = parts[0].split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        let integerDigits = String(mantissa[0])
        let fractionDigits = mantissa.count == 2 ? String(mantissa[1]) : ""

        // The value is 0.DIGITS x 10^pointPosition.
        let digits = Array(integerDigits + fractionDigits)
        let pointPosition = integerDigits.count + exponent

        var integerPart: [Character]
        var fractionPart: [Character]
        if pointPosition <= 0 {
            integerPart = ["0"]
            fractionPart = Array(repeating: "0", count: -pointPosition) + digits
        } else if pointPosition >= digits.count {
            integerPart = digits + Array(repeating: "0", count: pointPosition - digits.count)
            fractionPart = []
        } else {
            integerPart = Array(digits[..<pointPosition])
            fractionPart = Array(digits[pointPosition...])
        }
        while fractionPart.count < 3 { fractionPart.append("0") }

        var kept = integerPart + Array(fractionPart[0..<2])
        if fractionPart[2] >= "5" {
            var position = kept.count - 1
            while position >= 0 {
                if kept[position] == "9" {
                    kept[position] = "0"
                    position -= 1
                } else {
                    kept[position] = Character(String(Int(String(kept[position]))! + 1))
                    break
                }
            }
            if position < 0 { kept.insert("1", at: 0) }
        }

        // Leading zeros of the integer part collapse to one.
        var integerText = String(kept[0..<(kept.count - 2)])
        while integerText.count > 1, integerText.hasPrefix("0") { integerText.removeFirst() }
        return sign + integerText + "." + String(kept[(kept.count - 2)...])
    }
}
