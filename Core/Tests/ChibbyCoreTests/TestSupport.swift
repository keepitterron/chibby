// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

/// Asserts that `body` throws a ``ProjectionError`` whose message contains `fragment`
/// (case-insensitive), and returns that message.
@discardableResult
func assertThrowsProjectionError(
    containing fragment: String,
    file: StaticString = #filePath,
    line: UInt = #line,
    _ body: () throws -> Void
) -> String? {
    do {
        try body()
        XCTFail("Expected a ProjectionError containing \"\(fragment)\"", file: file, line: line)
        return nil
    } catch let error as ProjectionError {
        XCTAssertTrue(
            error.message.range(of: fragment, options: .caseInsensitive) != nil,
            "Expected \"\(fragment)\" in: \(error.message)",
            file: file,
            line: line
        )
        return error.message
    } catch {
        XCTFail("Unexpected error \(error)", file: file, line: line)
        return nil
    }
}

/// A live screen with no action on either side, which encodes; each test breaks one rule.
func bareLiveScreen() -> ProjectionFrame.LiveScreen {
    ProjectionFrame.LiveScreen(
        requestId: 0x01,
        headerBgColorId: .pureBlack,
        headerText: "",
        headerTextColorId: nil,
        bodyBgColorId: .pureBlack,
        leftActionIconId: .icNone,
        leftActionIconTintColorId: nil,
        leftActionContentIconId: nil,
        leftActionContentIconTintColorId: nil,
        leftActionBgColorId: nil,
        rightActionIconId: .icNone,
        rightActionIconTintColorId: nil,
        rightActionContentIconId: nil,
        rightActionContentIconTintColorId: nil,
        rightActionBgColorId: nil,
        contentBgColorId: .pureBlack,
        contentIconId: .icNone,
        contentIconTintColorId: nil,
        contentTextLine1: "",
        contentTextColorIdLine1: nil,
        contentTextLine2: "",
        contentTextColorIdLine2: nil
    )
}

/// A consistent MENU frame; each test overrides only the slot it puts under test.
func menuScreen(
    upActionIconId: IconId = .icNone,
    upActionIconTintColorId: ColorId? = nil,
    downActionIconId: IconId = .icNone,
    downActionIconTintColorId: ColorId? = nil,
    leftActionIconId: IconId = .icNone,
    leftActionIconTintColorId: ColorId? = nil,
    rightActionIconId: IconId = .icNone,
    rightActionIconTintColorId: ColorId? = nil,
    contentIconId: IconId = .icNone,
    contentIconTintColorId: ColorId? = nil
) -> ProjectionFrame.MenuScreen {
    ProjectionFrame.MenuScreen(
        requestId: 0x01,
        headerBgColorId: .pureBlack,
        headerText: "",
        headerTextColorId: nil,
        bodyBgColorId: .pureBlack,
        upActionIconId: upActionIconId,
        upActionIconTintColorId: upActionIconTintColorId,
        downActionIconId: downActionIconId,
        downActionIconTintColorId: downActionIconTintColorId,
        leftActionIconId: leftActionIconId,
        leftActionIconTintColorId: leftActionIconTintColorId,
        rightActionIconId: rightActionIconId,
        rightActionIconTintColorId: rightActionIconTintColorId,
        contentIconId: contentIconId,
        contentIconTintColorId: contentIconTintColorId,
        contentTextLine1: "",
        contentTextColorIdLine1: nil,
        contentTextLine2: "",
        contentTextColorIdLine2: nil
    )
}
