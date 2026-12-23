// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class PlaylistsPageProviderTests: XCTestCase {

    private let musicPage = StubPage("music")

    private func page(
        _ music: FakeMusic,
        copy: any ClusterTextResolver = EnglishClusterText()
    ) -> PlaylistsPageProvider {
        let musicPage = self.musicPage
        return PlaylistsPageProvider(music: music, copy: copy) { musicPage }
    }

    private func lines(_ page: PlaylistsPageProvider) -> [String] { page.mirror().lines }

    func testShowsTheNameAndThePlaceInTheList() {
        let page = page(FakeMusic(playlists: makePlaylists("Ride", "Rain", "Home")))
        _ = page.onInput(.next)
        let frame = page.render(requestId: 7).menu
        XCTAssertEqual(7, frame?.requestId)
        XCTAssertEqual("Playlists", frame?.headerText)
        XCTAssertEqual("Rain", frame?.contentTextLine1)
        XCTAssertEqual("2 of 3", frame?.contentTextLine2)
        XCTAssertEqual(.icNone, frame?.contentIconId)
        XCTAssertEqual(MirrorMenuPosition(index: 1, count: 3), page.mirror().menuPosition)
    }

    func testGoldenFrame() throws {
        let page = page(FakeMusic(playlists: makePlaylists("Ride", "Rain")))
        XCTAssertEqual(
            [
                0x01, 0x2A, 0x0E, 0x09, 0x50, 0x6C, 0x61, 0x79, 0x6C, 0x69, 0x73, 0x74, 0x73, 0x00, // "Playlists", white
                0x01, 0x0D, // menu, orange light
                0x00, // no up arrow on the first playlist
                0x04, 0x01, 0x01, 0x01, 0x02, 0x01, // down, left and right arrows, black
                0x00, // no content icon
                0x04, 0x52, 0x69, 0x64, 0x65, 0x00, // "Ride", white
                0x06, 0x31, 0x20, 0x6F, 0x66, 0x20, 0x32, 0x10, // "1 of 2", grey light
            ],
            [UInt8](try page.render(requestId: 0x2A).encode())
        )
    }

    func testTheCursorClampsAtBothEndsAndTheArrowsSaySo() {
        let page = page(FakeMusic(playlists: makePlaylists("Ride", "Rain")))
        XCTAssertEqual(.invalidate, page.onInput(.previous))
        XCTAssertEqual(0, page.selectionIndex)
        XCTAssertNil(page.mirror().menuArrows?.up)
        XCTAssertNotNil(page.mirror().menuArrows?.down)

        for _ in 0..<5 { XCTAssertEqual(.invalidate, page.onInput(.next)) }
        XCTAssertEqual(1, page.selectionIndex)
        XCTAssertNotNil(page.mirror().menuArrows?.up)
        XCTAssertNil(page.mirror().menuArrows?.down)

        _ = page.onInput(.previous)
        XCTAssertEqual(0, page.selectionIndex, "Presses against the end are not remembered")
    }

    func testTheCursorStartsOnTheSource() {
        let playlists = makePlaylists("Ride", "Rain", "Home")
        XCTAssertEqual(2, page(FakeMusic(source: "Home", playlists: playlists)).selectionIndex)
        XCTAssertEqual(0, page(FakeMusic(source: "Spotify", playlists: playlists)).selectionIndex)
        XCTAssertEqual(0, page(FakeMusic(playlists: playlists)).selectionIndex)
    }

    func testSelectPlaysThePlaylistAndHandsOverToTheMusicPage() {
        let music = FakeMusic(playlists: makePlaylists("Ride", "Rain"))
        let page = page(music)
        _ = page.onInput(.next)
        XCTAssertEqual(.replace(musicPage), page.onInput(.select))
        XCTAssertEqual(["play id1"], music.calls.value)
    }

    func testBackPopsMenuResetsAndTheVolumeKeysDoNothing() {
        let volume = FakeVolume()
        let page = page(FakeMusic(playlists: makePlaylists("Ride"), volume: volume))
        XCTAssertEqual(.pop, page.onInput(.back))
        XCTAssertEqual(.reset, page.onInput(.menu))
        XCTAssertEqual(.none, page.onInput(.volumeUp))
        XCTAssertEqual(.none, page.onInput(.volumeDown))
        XCTAssertEqual([], volume.calls.value)
    }

    func testAShrinkingListClampsTheCursor() {
        let music = FakeMusic(playlists: makePlaylists("Ride", "Rain", "Home"))
        let page = page(music)
        _ = page.onInput(.next)
        _ = page.onInput(.next)

        music.playlists = makePlaylists("Ride", "Rain")

        XCTAssertEqual(["Rain", "2 of 2"], lines(page))
        _ = page.onInput(.previous)
        XCTAssertEqual(["Ride", "1 of 2"], lines(page))
    }

    func testAnEmptyListFinishesThePageAndStillRenders() {
        let music = FakeMusic(playlists: makePlaylists("Ride"))
        let page = page(music)
        XCTAssertFalse(page.isFinished)

        music.playlists = []

        XCTAssertTrue(page.isFinished)
        XCTAssertNoThrow(try page.render(requestId: 1).encode())
        XCTAssertEqual([], lines(page))
        XCTAssertEqual(.invalidate, page.onInput(.next))
        XCTAssertEqual(.pop, page.onInput(.select))
        XCTAssertEqual([], music.calls.value)
    }

    func testMirrorDeclaresEveryZone() {
        XCTAssertEqual(
            [
                MirrorAction(.carouselPrevious, .previous, .up),
                MirrorAction(.carouselNext, .next, .down),
                MirrorAction(.playPlaylist, .select, .primary),
                MirrorAction(.goBack, .back, .left),
                MirrorAction(.play, .volumeMute, .right),
                MirrorAction(.openRootMenu, .menu, .header),
            ],
            page(FakeMusic(playlists: makePlaylists("Ride"))).mirror().actions
        )
    }

    func testTakesItsWordsFromTheResolver() {
        let frame = page(FakeMusic(playlists: makePlaylists("Ride")), copy: ClusterText { "<\($0)>" }).render(requestId: 1)
        XCTAssertEqual("<headerPlaylists>", frame.headerText)
        XCTAssertEqual("1 <positionOf> 1", frame.contentTextLine2)
    }

    func testAPlayerWithoutPlaylistsHasTheDefaults() {
        let music = SilentMusicControl()
        XCTAssertNil(music.source)
        XCTAssertEqual([], music.playlists)
        music.play(MusicPlaylist(id: "a", name: "b"))
    }
}
