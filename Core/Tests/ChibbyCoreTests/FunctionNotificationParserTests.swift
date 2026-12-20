// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class FunctionNotificationParserTests: XCTestCase {

    func testParseButton1To8ReturnsButtonPressedEvent() {
        let buttonMap: [(UInt8, FunctionId)] = [
            (1, .previous),
            (2, .next),
            (3, .back),
            (4, .select),
            (5, .volumeUp),
            (6, .volumeDown),
            (7, .volumeMute),
            (8, .menu),
        ]

        for (code, expected) in buttonMap {
            XCTAssertEqual(.buttonPressed(expected), FunctionNotificationParser.parse(Data([code])), "code \(code)")
        }
    }

    func testParseMode9And10ReturnsModeChangedEvent() {
        XCTAssertEqual(.modeChanged(.sabMode), FunctionNotificationParser.parse(Data([0x09])))
        XCTAssertEqual(.modeChanged(.huMode), FunctionNotificationParser.parse(Data([0x0A])))
    }

    func testParseInvalidOrEmptyPayloadReturnsNull() {
        XCTAssertNil(FunctionNotificationParser.parse(nil))
        XCTAssertNil(FunctionNotificationParser.parse(Data()))
        XCTAssertNil(FunctionNotificationParser.parse(Data([0x00])))
        XCTAssertNil(FunctionNotificationParser.parse(Data([0x0B])))
        XCTAssertNil(FunctionNotificationParser.parse(Data([0xFF])))
    }
}
