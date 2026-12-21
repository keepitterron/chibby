// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Number and time formatting shared by the writers: always `.` as decimal separator, whatever the
/// phone's language.
enum ExportFormat {

    /// `yyyy-MM-dd'T'HH:mm:ss.SSS'Z'`, in UTC.
    static func time(_ millis: Int64) -> String {
        let t = CivilTime(millis: millis, offsetSeconds: 0)
        return "\(t.day)T\(pad(t.hour)):\(pad(t.minute)):\(pad(t.second)).\(pad(t.millisecond, 3))Z"
    }

    /// `yyyy-MM-dd`, in `timeZone`.
    static func day(_ millis: Int64, in timeZone: TimeZone) -> String {
        CivilTime(millis: millis, timeZone: timeZone).day
    }

    /// Hour and minute in `timeZone`, two digits each.
    static func clock(_ millis: Int64, in timeZone: TimeZone, separator: String) -> String {
        let t = CivilTime(millis: millis, timeZone: timeZone)
        return pad(t.hour) + separator + pad(t.minute)
    }

    static func coordinate(_ value: Double) -> String { String(format: "%.7f", value) }

    static func twoDecimals(_ value: Double) -> String { String(format: "%.2f", value) }

    fileprivate static func pad(_ value: Int64, _ width: Int = 2) -> String {
        let digits = String(value)
        return String(repeating: "0", count: max(width - digits.count, 0)) + digits
    }
}

/// An instant as calendar fields, in the proleptic Gregorian calendar.
private struct CivilTime {
    let day: String
    let hour: Int64
    let minute: Int64
    let second: Int64
    let millisecond: Int64

    init(millis: Int64, timeZone: TimeZone) {
        let date = Date(timeIntervalSince1970: Double(millis) / 1_000)
        self.init(millis: millis, offsetSeconds: Int64(timeZone.secondsFromGMT(for: date)))
    }

    init(millis: Int64, offsetSeconds: Int64) {
        let dayMillis: Int64 = 86_400_000
        let local = millis + offsetSeconds * 1_000
        let ofDay = ((local % dayMillis) + dayMillis) % dayMillis
        hour = ofDay / 3_600_000
        minute = ofDay / 60_000 % 60
        second = ofDay / 1_000 % 60
        millisecond = ofDay % 1_000

        // Days counted from 1 March of year 0, in 400-year eras, so that a leap day ends a year.
        let shifted = (local - ofDay) / dayMillis + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let marchMonth = (5 * dayOfYear + 2) / 153
        let dayOfMonth = dayOfYear - (153 * marchMonth + 2) / 5 + 1
        let month = marchMonth < 10 ? marchMonth + 3 : marchMonth - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        day = "\(ExportFormat.pad(year, 4))-\(ExportFormat.pad(month))-\(ExportFormat.pad(dayOfMonth))"
    }
}
