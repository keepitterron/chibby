// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import ChibbyCore

final class ActiveIndicatorTests: XCTestCase {

    func testEachIndicatorCarriesItsBitOfTheStatusBarMask() {
        let bits = Dictionary(uniqueKeysWithValues: ActiveIndicator.allCases.map { ($0, $0.bit) })
        XCTAssertEqual(
            [.phone: 0x01, .navigation: 0x02, .music: 0x04, .message: 0x08, .mute: 0x10, .noNetwork: 0x20],
            bits
        )
    }

    func testMaskOfGoldenVectorG2NavigationAndMusic() {
        XCTAssertEqual(0x06, ActiveIndicator.maskOf([.navigation, .music]))
    }

    func testMaskOfCombinesPhoneAndNavigationWithOr() {
        XCTAssertEqual(0x03, ActiveIndicator.maskOf(Set([ActiveIndicator.phone, .navigation])))
    }

    func testMaskOfNothingLitIsZero() {
        XCTAssertEqual(0, ActiveIndicator.maskOf([ActiveIndicator]()))
    }

    func testMaskOfEveryIndicatorFillsTheSixLowBits() {
        XCTAssertEqual(0x3F, ActiveIndicator.maskOf(ActiveIndicator.allCases))
    }
}
