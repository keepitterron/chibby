// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import ChibbyCore

/// What the rider hears is decided here: three slots, three hours apart, counted from the moment
/// the reading was taken and not from the top of the hour.
final class WeatherForecastSelectionTests: XCTestCase {

    private let hour: Int64 = 3_600

    /// A full day of hourly slots, the way `forecast_days=2` answers it, starting at midnight.
    private func dayOfSamples(hours: Int = 24, from: Int64 = 0) -> [HourlySample] {
        (0..<hours).map { index in
            HourlySample(
                epochSeconds: from + Int64(index) * hour,
                temperature: 10 + index,
                condition: WmoConditionMapper.map(0)
            )
        }
    }

    /// 10:30, so no slot lands exactly on `now + 3h` and the rounding rule has to show itself.
    private var halfPastTen: Int64 { (10 * hour + 1800) * 1000 }

    func testPicksThreeSlotsThreeHoursApart() {
        let segments = selectForecastSegments(dayOfSamples(), nowMillis: halfPastTen)

        XCTAssertEqual(segments.count, 3)
        XCTAssertEqual(segments.map(\.timestamp), [14 * hour * 1000, 17 * hour * 1000, 20 * hour * 1000])
    }

    /// The response starts at midnight whatever time it is asked, so most of what it carries is
    /// already gone. The first slot said out loud is the first one at least three hours away, which
    /// at 10:30 is 14:00 and not 13:00.
    func testSkipsEverySlotAlreadyGoneAndEverySlotTooCloseToNow() {
        let segments = selectForecastSegments(dayOfSamples(), nowMillis: halfPastTen)

        XCTAssertEqual(segments.first?.timestamp, 14 * hour * 1000)
    }

    /// Nothing further to say is a valid answer: the window ran out, the reading did not.
    func testFewerSlotsThanAskedForIsAValidSelection() {
        let segments = selectForecastSegments(dayOfSamples(hours: 18), nowMillis: halfPastTen)

        XCTAssertEqual(segments.count, 2)
        XCTAssertEqual(segments.map(\.timestamp), [14 * hour * 1000, 17 * hour * 1000])
    }

    func testNoSamplesIsNoSegments() {
        XCTAssertEqual(selectForecastSegments([], nowMillis: 0), [])
    }

    func testAWindowThatIsAllPastIsNoSegments() {
        XCTAssertEqual(selectForecastSegments(dayOfSamples(), nowMillis: 23 * hour * 1000), [])
    }

    /// The segment says what its slot said: same caption, same icon family, same table.
    func testASegmentCarriesTheConditionAndTheTypeOfItsSample() {
        let samples = [
            HourlySample(epochSeconds: 20 * hour, temperature: 13, condition: WmoConditionMapper.map(61)),
        ]

        let segment = selectForecastSegments(samples, nowMillis: halfPastTen).first

        XCTAssertEqual(
            segment,
            WeatherForecastSegment(timestamp: 20 * hour * 1000, temperature: 13, caption: .rain, type: .rain)
        )
    }

    /// The spacing is measured from the slot that was picked and not from a fixed grid, so it holds
    /// even if the response ever answers something other than one slot per hour.
    func testTheSpacingIsMeasuredFromTheSlotBeforeAndNotFromAFixedGrid() {
        let sparse = [
            HourlySample(epochSeconds: 14 * hour, temperature: 20, condition: WmoConditionMapper.map(0)),
            HourlySample(epochSeconds: 16 * hour, temperature: 19, condition: WmoConditionMapper.map(0)),
            HourlySample(epochSeconds: 18 * hour, temperature: 18, condition: WmoConditionMapper.map(0)),
            HourlySample(epochSeconds: 21 * hour, temperature: 15, condition: WmoConditionMapper.map(0)),
        ]

        let segments = selectForecastSegments(sparse, nowMillis: halfPastTen)

        XCTAssertEqual(segments.map(\.timestamp), [14 * hour * 1000, 18 * hour * 1000, 21 * hour * 1000])
    }

    func testSegmentsComeBackInChronologicalOrderWhateverOrderTheyArrivedIn() {
        let segments = selectForecastSegments(dayOfSamples().reversed(), nowMillis: halfPastTen)

        XCTAssertEqual(segments.map(\.timestamp), [14 * hour * 1000, 17 * hour * 1000, 20 * hour * 1000])
    }
}
