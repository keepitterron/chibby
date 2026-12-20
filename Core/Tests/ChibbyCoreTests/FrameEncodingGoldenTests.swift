// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class FrameEncodingGoldenTests: XCTestCase {

    func testEncodeGoldenVectorG1RequestSabMode() throws {
        let frame = ProjectionFrame.RequestSabMode(requestId: 0x05)
        XCTAssertEqual(Data([0x0A, 0x05]), try frame.encode())
    }

    func testEncodeGoldenVectorG2ActiveIndicators() throws {
        let frame = ProjectionFrame.ActiveIndicators(
            requestId: 0x10,
            indicatorMask: 0x02 | 0x04 // NAVIGATION (0x02) | MUSIC (0x04) = 0x06
        )
        XCTAssertEqual(Data([0x03, 0x10, 0x00, 0x06]), try frame.encode())
    }

    func testEncodeGoldenVectorG3DismissModal() throws {
        let frame = ProjectionFrame.DismissModal(requestId: 0x22)
        XCTAssertEqual(Data([0x02, 0x22, 0x00, 0x00, 0x00]), try frame.encode())
    }

    func testEncodeGoldenVectorG4LiveScreenMinimal() throws {
        let encoded = try bareLiveScreen().encode()

        let expected: [UInt8] = [
            0x01, 0x01, 0x01, 0x00, 0x02, 0x01, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00,
        ]
        XCTAssertEqual(12, encoded.count)
        XCTAssertEqual(Data(expected), encoded)
    }

    func testEncodeLiveScreenThrowsWhenLeftActionInconsistent() {
        var frame = bareLiveScreen()
        frame.leftActionIconId = .liveArrowLeft
        frame.leftActionIconTintColorId = .orange
        frame.leftActionContentIconId = nil // Missing attribute!

        assertThrowsProjectionError(containing: "Left action requires all 4 attributes") {
            _ = try frame.encode()
        }
    }

    func testEncodeGoldenVectorG7PopUpWithOneActionButton() throws {
        let frame = ProjectionFrame.PopUp(
            requestId: 0x07,
            bgColorId: .pureBlack,
            iconId: .weatherSunny, // 0x0A
            iconTintColorId: .negative, // 0x02
            text: "Aviso",
            textColorId: .negative, // 0x02
            leftActionIconId: try XCTUnwrap(IconId.fromId(0x15)), // 0x15 (DA_LANE_STUB)
            leftActionIconTintColorId: .negative, // 0x02
            leftActionContentIconId: try XCTUnwrap(IconId.fromId(0x16)), // 0x16 (DA_LANEGUIDANCE_TICK)
            leftActionContentIconTintColorId: .negative, // 0x02
            leftActionBgColorId: .positive, // 0x03
            rightActionIconId: .icNone // 0x00
        )
        let encoded = try frame.encode()

        let expected: [UInt8] = [
            0x02, 0x07, 0x01, 0x0A, 0x02, 0x05,
            0x41, 0x76, 0x69, 0x73, 0x6F, 0x02,
            0x15, 0x02, 0x16, 0x02, 0x03, 0x00,
        ]
        XCTAssertEqual(18, encoded.count)
        XCTAssertEqual(Data(expected), encoded)
    }

    func testEncodeGoldenVectorG8MenuScreenWithFourArrowsAndOneTextLine() throws {
        let frame = ProjectionFrame.MenuScreen(
            requestId: 0x08,
            headerBgColorId: .pureBlack,
            headerText: "Menu",
            headerTextColorId: .negative, // 0x02
            bodyBgColorId: .pureBlack,
            upActionIconId: .menuArrowLeft, // 0x01
            upActionIconTintColorId: .negative, // 0x02
            downActionIconId: .menuArrowRight, // 0x02
            downActionIconTintColorId: .negative, // 0x02
            leftActionIconId: .menuArrowUp, // 0x03
            leftActionIconTintColorId: .negative, // 0x02
            rightActionIconId: .menuArrowDown, // 0x04
            rightActionIconTintColorId: .negative, // 0x02
            contentIconId: .menuArrowRightBig, // 0x05
            contentIconTintColorId: .negative, // 0x02
            contentTextLine1: "Opcion 1",
            contentTextColorIdLine1: .negative, // 0x02
            contentTextLine2: "",
            contentTextColorIdLine2: nil
        )
        let encoded = try frame.encode()

        let expected: [UInt8] = [
            0x01, 0x08, 0x01, 0x04, 0x4D, 0x65, 0x6E, 0x75, 0x02,
            0x01, 0x01, 0x01, 0x02, 0x02, 0x02, 0x03, 0x02, 0x04,
            0x02, 0x05, 0x02, 0x08, 0x4F, 0x70, 0x63, 0x69, 0x6F,
            0x6E, 0x20, 0x31, 0x02, 0x00,
        ]
        XCTAssertEqual(32, encoded.count)
        XCTAssertEqual(Data(expected), encoded)
    }

    func testEncodePopUpThrowsWhenRightActionPresentWithoutLeftAction() {
        let frame = ProjectionFrame.PopUp(
            requestId: 0x01,
            bgColorId: .pureBlack,
            iconId: .dfuWarning,
            iconTintColorId: nil,
            text: "Error",
            textColorId: .pureWhite,
            leftActionIconId: .icNone,
            rightActionIconId: .liveAccept
        )

        assertThrowsProjectionError(containing: "right action requires left action") {
            _ = try frame.encode()
        }
    }

    func testEncodePopUpWithBothActionsEmitsTenByteActionBlock() throws {
        let frame = ProjectionFrame.PopUp(
            requestId: 0x02,
            bgColorId: .pureBlack,
            iconId: .incomingCall,
            iconTintColorId: nil,
            text: "Call",
            textColorId: .pureWhite,
            leftActionIconId: .popupHangup,
            leftActionIconTintColorId: .negative,
            leftActionContentIconId: .icNone,
            leftActionContentIconTintColorId: nil,
            leftActionBgColorId: .negative,
            rightActionIconId: .popupAccept,
            rightActionIconTintColorId: .positive,
            rightActionContentIconId: .icNone,
            rightActionContentIconTintColorId: nil,
            rightActionBgColorId: .positive
        )

        // Base popup without actions = cmd(1) + reqId(1) + bg(1) + icon(1) + text(1+4+1) = 10 B
        // With both actions = 10 B + 10 B = 20 B
        XCTAssertEqual(20, try frame.encode().count)
    }

    func testEncodePopUpWithoutActionsOmitsActionBlockEntirely() throws {
        let frame = ProjectionFrame.PopUp(
            requestId: 0x03,
            bgColorId: .pureBlack,
            iconId: .dfuWarning,
            iconTintColorId: nil,
            text: "Notice",
            textColorId: .pureWhite,
            leftActionIconId: .icNone,
            rightActionIconId: .icNone
        )

        // cmd(1) + reqId(1) + bg(1) + icon(1) + text(1+6+1) = 12 B
        XCTAssertEqual(12, try frame.encode().count)
    }

    /// Holds for every one of the five MENU icon slots: the tint byte follows its icon only when
    /// that icon is present, so an inconsistent pair silently shortens or lengthens the frame and
    /// shifts every field after it.
    func testEncodeMenuScreenThrowsWhenAVisibleIconOmitsItsTint() {
        let frame = menuScreen(rightActionIconId: .menuArrowRight, rightActionIconTintColorId: nil)
        assertThrowsProjectionError(containing: "Right action") { _ = try frame.encode() }
    }

    func testEncodeMenuScreenThrowsWhenAnAbsentIconCarriesATint() {
        let frame = menuScreen(contentIconId: .icNone, contentIconTintColorId: .pureWhite)
        assertThrowsProjectionError(containing: "Content icon") { _ = try frame.encode() }
    }

    func testEncodeLiveScreenThrowsWhenTheContentIconOmitsItsTint() {
        var frame = bareLiveScreen()
        frame.contentIconId = .navigation
        frame.contentIconTintColorId = nil
        assertThrowsProjectionError(containing: "Content icon") { _ = try frame.encode() }
    }

    func testEncodeLiveScreenThrowsWhenRightActionInconsistent() {
        var frame = bareLiveScreen()
        frame.rightActionIconId = .liveArrowRight
        frame.rightActionIconTintColorId = .orange
        assertThrowsProjectionError(containing: "Right action requires all 4 attributes") { _ = try frame.encode() }
    }

    func testEncodeLiveScreenThrowsWhenAnAbsentLeftActionCarriesAttributes() {
        var frame = bareLiveScreen()
        frame.leftActionBgColorId = .orange
        assertThrowsProjectionError(containing: "Left action attributes must be null") { _ = try frame.encode() }
    }

    func testEncodeLiveScreenThrowsWhenAnAbsentRightActionCarriesAttributes() {
        var frame = bareLiveScreen()
        frame.rightActionContentIconId = .liveArrowRight
        assertThrowsProjectionError(containing: "Right action attributes must be null") { _ = try frame.encode() }
    }

    func testEncodeActiveIndicatorsWithNegativeMaskExtendsSignHighByte() throws {
        let frame = ProjectionFrame.ActiveIndicators(requestId: 0x01, indicatorMask: -1)
        XCTAssertEqual(Data([0x03, 0x01, 0xFF, 0xFF]), try frame.encode())
    }

    /// A request id above 255 keeps only its low byte on the wire.
    func testRequestIdIsMaskedToItsLowByte() throws {
        XCTAssertEqual(Data([0x0A, 0x01]), try ProjectionFrame.RequestSabMode(requestId: 0x101).encode())
    }
}
