// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

/// What the dash has room for: 30 UTF-8 bytes in the header and in each line, and 18 characters in a
/// header made from data.
final class DashTextLimitTests: XCTestCase {

    /// Text over the budget, and what is left of it.
    private let samples: [(String, String)] = [
        (String(repeating: "x", count: 40), String(repeating: "x", count: 30)),
        (String(repeating: "夜", count: 20), String(repeating: "夜", count: 10)),
        ("a" + String(repeating: "é", count: 20), "a" + String(repeating: "é", count: 14)),
        (String(repeating: "🎵", count: 10), String(repeating: "🎵", count: 7)),
    ]

    /// Header, line 1 and line 2 of an encoded base screen without a content icon.
    private func wireTexts(_ frame: PageFrame) throws -> [String] {
        let bytes = [UInt8](try frame.encode())
        func text(at offset: Int) -> (String, end: Int) {
            let end = offset + 1 + Int(bytes[offset])
            return (String(decoding: bytes[(offset + 1)..<end], as: UTF8.self), end + 1)
        }
        let header = text(at: 3)
        // Body type and background, then the arrows of a menu or the two blocks of a live screen.
        var offset = header.end + 2
        if bytes[header.end] == 0x01 {
            for _ in 0..<4 { offset += bytes[offset] == 0 ? 1 : 2 }
            offset += 1
        } else {
            for _ in 0..<2 { offset += bytes[offset] == 0 ? 1 : 5 }
            offset += 2
        }
        let line1 = text(at: offset)
        let line2 = text(at: line1.end)
        XCTAssertEqual(bytes.count, line2.end)
        return [header.0, line1.0, line2.0]
    }

    func testFitCutsAtThirtyBytesBetweenCodePoints() {
        for (long, cut) in samples {
            XCTAssertEqual(cut, TextBudget.line.fit(long))
            XCTAssertLessThanOrEqual(cut.utf8.count, 30)
        }
        XCTAssertEqual("Café", TextBudget.line.fit("Café"))
        XCTAssertEqual(90, TextBudget.popUp.fit(String(repeating: "x", count: 120)).count)
    }

    func testTheHeaderAndBothLinesOfALiveScreenAreCutOnTheWire() throws {
        for (long, cut) in samples {
            let frame = PageFrame.live(LiveScreenPresets.music(requestId: 1, header: long, title: long, artist: long))
            XCTAssertEqual([cut, cut, cut], try wireTexts(frame))
        }
    }

    func testTheHeaderAndBothLinesOfAMenuAreCutOnTheWire() throws {
        for (long, cut) in samples {
            let page = RootMenuPageProvider(
                entries: { [.music] },
                music: FakeMusic(playing: true, title: long, artist: long),
                weather: nil,
                pageFactory: { StubPage("\($0)") },
                copy: ClusterText { _ in long }
            )
            XCTAssertEqual([cut, cut, cut], try wireTexts(page.render(requestId: 1)))
        }
    }

    func testTheMirrorShowsWhatTheDashReceived() throws {
        for (long, _) in samples {
            let music = FakeMusic(playing: true, title: long, artist: long, source: long, playlists: [MusicPlaylist(id: "1", name: long)])
            let copy = EnglishClusterText()
            let pages: [any PageProvider] = [
                MusicPageProvider(music: music, copy: copy),
                PlaylistsPageProvider(music: music, copy: copy) { StubPage("music") },
            ]
            for page in pages {
                let mirror = page.mirror()
                XCTAssertEqual(try wireTexts(page.render(requestId: 1)), [mirror.title ?? ""] + mirror.lines)
            }
        }
    }

    func testADataHeaderHasAtMostEighteenCharactersWithTheDots() {
        XCTAssertEqual("Road trip", DataHeader.text("Road trip"))
        XCTAssertEqual("123456789012345678", DataHeader.text("123456789012345678"))
        XCTAssertEqual("123456789012345...", DataHeader.text("1234567890123456789"))
        XCTAssertEqual("Best of eighty...", DataHeader.text("Best of eighty two hits"), "No space before the dots")
    }

    func testAMultiByteDataHeaderKeepsItsDotsWithinTheByteBudget() {
        XCTAssertEqual("夜のドライブ", DataHeader.text("夜のドライブ"))
        XCTAssertEqual(String(repeating: "夜", count: 9) + "...", DataHeader.text(String(repeating: "夜", count: 12)))
        XCTAssertEqual(String(repeating: "é", count: 13) + "...", DataHeader.text(String(repeating: "é", count: 18)))
        XCTAssertEqual(String(repeating: "🎵", count: 6) + "...", DataHeader.text(String(repeating: "🎵", count: 8)))
        for (long, _) in samples {
            let header = DataHeader.text(long) ?? ""
            XCTAssertLessThanOrEqual(header.count, 18)
            XCTAssertLessThanOrEqual(header.utf8.count, 30)
            XCTAssertTrue(header.hasSuffix("..."))
        }
    }

    func testABlankDataHeaderIsNone() {
        XCTAssertNil(DataHeader.text(nil))
        XCTAssertNil(DataHeader.text(""))
        XCTAssertNil(DataHeader.text(" \n"))
        XCTAssertEqual("Ride", DataHeader.text(" Ride "))
    }
}
