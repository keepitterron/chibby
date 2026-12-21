// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import ChibbyCore

final class WeatherConditionMapperTests: XCTestCase {

    private let expected: [Int: WmoCondition] = [
        0: WmoCondition(type: .sunny, caption: .clear),
        1: WmoCondition(type: .sunAndCloud, caption: .mainlyClear),
        2: WmoCondition(type: .sunAndCloud, caption: .partlyCloudy),
        3: WmoCondition(type: .cloudy, caption: .overcast),
        45: WmoCondition(type: .fog, caption: .fog),
        48: WmoCondition(type: .fog, caption: .rimeFog),
        51: WmoCondition(type: .rain, caption: .drizzle),
        53: WmoCondition(type: .rain, caption: .drizzle),
        55: WmoCondition(type: .rain, caption: .drizzle),
        56: WmoCondition(type: .rain, caption: .freezingDrizzle),
        57: WmoCondition(type: .rain, caption: .freezingDrizzle),
        61: WmoCondition(type: .rain, caption: .rain),
        63: WmoCondition(type: .rain, caption: .rain),
        65: WmoCondition(type: .rain, caption: .rain),
        66: WmoCondition(type: .rain, caption: .freezingRain),
        67: WmoCondition(type: .rain, caption: .freezingRain),
        71: WmoCondition(type: .snow, caption: .snow),
        73: WmoCondition(type: .snow, caption: .snow),
        75: WmoCondition(type: .snow, caption: .snow),
        77: WmoCondition(type: .snow, caption: .snowGrains),
        80: WmoCondition(type: .rain, caption: .rainShowers),
        81: WmoCondition(type: .rain, caption: .rainShowers),
        82: WmoCondition(type: .rain, caption: .rainShowers),
        85: WmoCondition(type: .snow, caption: .snowShowers),
        86: WmoCondition(type: .snow, caption: .snowShowers),
        95: WmoCondition(type: .storm, caption: .thunderstorm),
        96: WmoCondition(type: .storm, caption: .thunderstormWithHail),
        99: WmoCondition(type: .storm, caption: .thunderstormWithHail),
    ]

    func testMapsEveryDocumentedWmoCodeToItsConditionType() {
        for (code, condition) in expected {
            XCTAssertEqual(WmoConditionMapper.map(code), condition, "WMO code \(code)")
        }
    }

    func testMapsUnknownCodesToUnknownWithoutThrowing() {
        for code in [-1, 4, 30, 100, 999, Int(Int32.max), Int(Int32.min)] {
            XCTAssertEqual(
                WmoConditionMapper.map(code),
                WmoCondition(type: .unknown, caption: .unknown),
                "WMO code \(code) has no meaning and must degrade, not guess"
            )
        }
    }

    /// CLEAR is the night-time clear sky. Day and night are not modelled, so clear sky is always
    /// SUNNY and CLEAR is unreachable from the real provider.
    func testClearSkyIsSunnyBecauseThereIsNoDayNightFlag() {
        XCTAssertEqual(WmoConditionMapper.map(0).type, .sunny)

        let reachable = Set((-5...120).map { WmoConditionMapper.map($0).type })
        XCTAssertFalse(reachable.contains(.clear), "CLEAR needs a day/night flag the provider does not send")
    }

    /// The seventeen captions and the codes are one table read from two sides: a caption nothing
    /// maps to is a string somebody translated and nobody ever shows.
    func testEveryCaptionIsReachableFromSomeCode() {
        let reached = Set((-5...120).map { WmoConditionMapper.map($0).caption })

        XCTAssertEqual(Set(WmoCaption.allCases).subtracting(reached), [])
        XCTAssertEqual(WmoCaption.allCases.count, 17)
    }
}
