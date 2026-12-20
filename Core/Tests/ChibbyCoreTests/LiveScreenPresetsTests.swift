// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class LiveScreenPresetsTests: XCTestCase {

    // MARK: Golden vector

    /// A golden wire vector whose frame comes from `LiveScreenPresets.music(...)`.
    func testEncodeGoldenVectorG5LiveScreenFullActions() throws {
        let frame = LiveScreenPresets.music(
            requestId: 0x05,
            header: "Music",
            title: "Song",
            artist: "Artist",
            playing: false
        )
        let encoded = try frame.encode()

        let expected: [UInt8] = [
            0x01, 0x05, 0x0E, 0x05, 0x4D, 0x75, 0x73, 0x69, 0x63, 0x00,
            0x02, 0x0E,
            0x01, 0x01, 0x03, 0x00, 0x0D, // Left action 5-tuple
            0x02, 0x01, 0x05, 0x00, 0x0D, // Right action 5-tuple
            0x0F, 0x00,
            0x04, 0x53, 0x6F, 0x6E, 0x67, 0x00,
            0x06, 0x41, 0x72, 0x74, 0x69, 0x73, 0x74, 0x00,
        ]
        XCTAssertEqual(38, encoded.count)
        XCTAssertEqual(Data(expected), encoded)
    }

    // MARK: Music

    func testPlayingShowsPauseAndPausedShowsPlay() {
        XCTAssertEqual(IconId.livePause, LiveScreenPresets.music(requestId: 1, header: "M", title: "t", artist: "a", playing: true).leftActionContentIconId)
        XCTAssertEqual(IconId.livePlay, LiveScreenPresets.music(requestId: 1, header: "M", title: "t", artist: "a", playing: false).leftActionContentIconId)
    }

    func testMissingTitleShowsTheHeader() throws {
        let frame = LiveScreenPresets.music(requestId: 1, header: "Music", title: "", artist: "", playing: true)
        XCTAssertEqual("Music", frame.contentTextLine1)
        XCTAssertEqual("", frame.contentTextLine2)
        XCTAssertNil(frame.contentTextColorIdLine2)
        XCTAssertNoThrow(try frame.encode())
    }

    func testShouldTakeTheHeaderFromItsCaller() {
        XCTAssertEqual("HEADER", LiveScreenPresets.music(requestId: 1, header: "HEADER", title: "t", artist: "a", playing: true).headerText)
    }

    func testLongTitleIsTruncatedToThirtyBytesOnTheWire() throws {
        let title = String(repeating: "ñ", count: 20)
        let encoded = [UInt8](try LiveScreenPresets.music(requestId: 1, header: "M", title: title, artist: "", playing: true).encode())
        // cmd, req, headerBg, header TLV (1+1+1), body type, body bg, left 5, right 5, content bg, icon
        let line1Offset = 3 + 3 + 2 + 5 + 5 + 2
        XCTAssertEqual(30, encoded[line1Offset])
    }

    func testMusicLoadingShouldConfigureOrangeThemeWithLoadingIconAndEmptyActionsAndLine2() {
        let frame = LiveScreenPresets.musicLoading(requestId: 1, header: "Loading")

        XCTAssertEqual(ColorId.orange, frame.headerBgColorId)
        XCTAssertEqual(ColorId.orange, frame.bodyBgColorId)
        XCTAssertEqual(ColorId.orangeDark, frame.contentBgColorId)
        XCTAssertEqual("Loading", frame.headerText)
        XCTAssertEqual(ColorId.pureWhite, frame.headerTextColorId)
        XCTAssertEqual(IconId.loading, frame.contentIconId)
        XCTAssertEqual(ColorId.pureWhite, frame.contentIconTintColorId)
        XCTAssertEqual(IconId.icNone, frame.leftActionIconId)
        XCTAssertNil(frame.leftActionBgColorId)
        XCTAssertEqual(IconId.icNone, frame.rightActionIconId)
        XCTAssertNil(frame.rightActionBgColorId)
        XCTAssertEqual("", frame.contentTextLine1)
        XCTAssertEqual("", frame.contentTextLine2)
    }

    func testMusicErrorShouldConfigureOrangeThemeWithDfuWarningAndLeftCancelButton() {
        let frame = LiveScreenPresets.musicError(requestId: 1, header: "App Error")

        XCTAssertEqual(ColorId.orange, frame.headerBgColorId)
        XCTAssertEqual(ColorId.orange, frame.bodyBgColorId)
        XCTAssertEqual(ColorId.orangeDark, frame.contentBgColorId)
        XCTAssertEqual("App Error", frame.headerText)
        XCTAssertEqual(ColorId.pureWhite, frame.headerTextColorId)
        XCTAssertEqual(IconId.dfuWarning, frame.contentIconId)
        XCTAssertEqual(ColorId.pureWhite, frame.contentIconTintColorId)
        XCTAssertEqual(IconId.liveArrowLeft, frame.leftActionIconId)
        XCTAssertEqual(ColorId.pureBlack, frame.leftActionIconTintColorId)
        XCTAssertEqual(IconId.liveCancelOneButton, frame.leftActionContentIconId)
        XCTAssertEqual(ColorId.pureWhite, frame.leftActionContentIconTintColorId)
        XCTAssertEqual(ColorId.orangeLight, frame.leftActionBgColorId)
        XCTAssertEqual(IconId.icNone, frame.rightActionIconId)
        XCTAssertNil(frame.rightActionBgColorId)
        XCTAssertEqual("", frame.contentTextLine1)
        XCTAssertEqual("", frame.contentTextLine2)
    }

    // MARK: Catalogue rules

    private var catalogue: [(String, ProjectionFrame.LiveScreen)] {
        [
            ("music", LiveScreenPresets.music(requestId: 1, header: "Music", title: "Title", artist: "Artist", playing: true)),
            ("music without artist", LiveScreenPresets.music(requestId: 1, header: "Music", title: "Title", artist: "", playing: true)),
            ("musicLoading", LiveScreenPresets.musicLoading(requestId: 1, header: "Loading")),
            ("musicError", LiveScreenPresets.musicError(requestId: 1, header: "App Error")),
            ("idle", LiveScreenPresets.idle(requestId: 1)),
        ]
    }

    /// The cluster rejects a content icon together with a second content line (status 0x0C at the
    /// contentIconId byte).
    func testShouldNeverSendAContentIconTogetherWithASecondContentLine() {
        for (name, screen) in catalogue {
            let hasContentIcon = screen.contentIconId != .icNone
            let hasSecondLine = !(screen.contentTextLine2 ?? "").isEmpty
            XCTAssertFalse(hasContentIcon && hasSecondLine, name)
        }
    }

    func testShouldDropTheContentIconTintAlongWithTheIcon() {
        for (name, screen) in catalogue {
            XCTAssertEqual(screen.contentIconId != .icNone, screen.contentIconTintColorId != nil, name)
        }
    }

    func testEveryPresetEncodes() {
        for (name, screen) in catalogue {
            XCTAssertNoThrow(try screen.encode(), name)
        }
    }

    /// The arrow of an action zone is drawn in `pureBlack` over the light shade of the zone.
    func testShouldTintEveryActionArrowBlack() {
        let screens = [
            LiveScreenPresets.music(requestId: 1, header: "Music", title: "Title", artist: "Artist", playing: true),
            LiveScreenPresets.musicError(requestId: 1, header: "Music"),
        ]
        for screen in screens {
            let tints = [screen.leftActionIconTintColorId, screen.rightActionIconTintColorId].compactMap { $0 }
            XCTAssertFalse(tints.isEmpty)
            for tint in tints {
                XCTAssertEqual(ColorId.pureBlack, tint)
            }
        }
    }

    func testShouldPaintBodyWithHeaderColourAndContentWithItsDarkShade() {
        let music = LiveScreenPresets.music(requestId: 1, header: "Music", title: "Title", artist: "Artist", playing: true)
        XCTAssertEqual(music.headerBgColorId, music.bodyBgColorId)
        XCTAssertEqual(ColorId.orange, music.headerBgColorId)
        XCTAssertEqual(ColorId.orangeDark, music.contentBgColorId)
    }

    func testShouldKeepTheIdleScreenFullyBlack() {
        let idle = LiveScreenPresets.idle(requestId: 1)
        XCTAssertEqual(ColorId.pureBlack, idle.headerBgColorId)
        XCTAssertEqual(ColorId.pureBlack, idle.bodyBgColorId)
        XCTAssertEqual(ColorId.pureBlack, idle.contentBgColorId)
    }

    /// Every colour the presets reference lies in the 0...18 catalogue.
    func testColourSlotsStayWithinTheCatalogue() {
        XCTAssertEqual(19, ColorId.allCases.count)
        XCTAssertEqual(18, ColorId.allCases.map(\.id).max())
    }
}
