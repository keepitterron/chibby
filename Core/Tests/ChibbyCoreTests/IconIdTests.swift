// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import ChibbyCore

final class IconIdTests: XCTestCase {

    func testCanonicalIdsMatchSpecAEnumCatalog() {
        XCTAssertEqual(0, IconId.icNone.id)

        // Menu arrows
        XCTAssertEqual(1, IconId.menuArrowLeft.id)
        XCTAssertEqual(2, IconId.menuArrowRight.id)
        XCTAssertEqual(3, IconId.menuArrowUp.id)
        XCTAssertEqual(4, IconId.menuArrowDown.id)
        XCTAssertEqual(5, IconId.menuArrowRightBig.id)

        // Weather
        XCTAssertEqual(10, IconId.weatherSunny.id)
        XCTAssertEqual(17, IconId.weatherFog.id)
        XCTAssertEqual(90, IconId.forecast.id)
        XCTAssertEqual(91, IconId.noWeather.id)

        // Lane guidance
        XCTAssertEqual(18, IconId.daLaneDots.id)
        XCTAssertEqual(30, IconId.daLaneUturn.id)
        XCTAssertEqual(31, IconId.daLaneNormalShortLeft.id)
        XCTAssertEqual(38, IconId.daLaneUturnLeft.id)

        // Navigation maneuvers
        XCTAssertEqual(39, IconId.daTurnStraight.id)
        XCTAssertEqual(44, IconId.daTurnRight.id)
        XCTAssertEqual(53, IconId.daTurnLeft.id)
        XCTAssertEqual(62, IconId.daTurnRoundabout1.id)
        XCTAssertEqual(69, IconId.daTurnRoundabout8.id)
        XCTAssertEqual(70, IconId.daTurnRoundabout1Left.id)
        XCTAssertEqual(77, IconId.daTurnRoundabout8Left.id)

        // Telephony, PDI, DFU, Volume
        XCTAssertEqual(86, IconId.dfuWarning.id)
        XCTAssertEqual(94, IconId.activeMusic.id)
        XCTAssertEqual(107, IconId.incomingCall.id)
        XCTAssertEqual(111, IconId.musicPlayer.id)
        XCTAssertEqual(117, IconId.volumeStatic.id)
        XCTAssertEqual(123, IconId.volumeLevel5.id)
    }

    func testFromIdResolvesValidAndInvalidCodes() {
        XCTAssertEqual(IconId.icNone, IconId.fromId(0))
        XCTAssertNotNil(IconId.fromId(44))
        XCTAssertNil(IconId.fromId(999))
    }

    /// Ids are scoped to the slot, so icons sharing a byte stay distinct values.
    func testIconsSharingAnIdAreDistinct() {
        XCTAssertEqual(IconId.liveArrowLeft.id, IconId.menuArrowLeft.id)
        XCTAssertNotEqual(IconId.liveArrowLeft, IconId.menuArrowLeft)
        XCTAssertEqual(IconId.menuArrowLeft, IconId.fromId(1))
        XCTAssertEqual(164, IconId.allCases.count)
        XCTAssertEqual(164, Set(IconId.allCases).count)
    }
}
