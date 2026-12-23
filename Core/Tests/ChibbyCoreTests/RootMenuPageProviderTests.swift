// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RootMenuPageProviderTests: XCTestCase {

    private let english = EnglishClusterText()
    private let built = Locked<[RootMenuItem]>([])

    private func provider(
        entries: @escaping @Sendable () -> [RootMenuItem] = { RootMenuItem.allCases },
        music: (any MusicControl)? = nil,
        weather: (any WeatherPageSource)? = nil,
        loading: (() -> any PageProvider)? = nil
    ) -> RootMenuPageProvider {
        let built = self.built
        return RootMenuPageProvider(
            entries: entries,
            music: music,
            weather: weather,
            pageFactory: { item in
                built.mutate { $0.append(item) }
                return StubPage("\(item)")
            },
            copy: english,
            musicLoadingPageFactory: loading
        )
    }

    private func menu(_ page: RootMenuPageProvider, _ requestId: Int = 1) -> ProjectionFrame.MenuScreen {
        page.render(requestId: requestId).menu!
    }

    private func moveTo(_ item: RootMenuItem, _ page: RootMenuPageProvider) {
        for _ in 0..<page.items.firstIndex(of: item)! { _ = page.onInput(.next) }
    }

    // MARK: Cursor

    func testRendersTheSelectedItemTitleInTheMenuHeader() {
        XCTAssertEqual("Weather", menu(provider()).headerText)
    }

    func testCanonicalMenuItemOrder() {
        XCTAssertEqual([.weather, .music, .playlists, .volume], RootMenuItem.allCases)
        XCTAssertEqual(["Weather", "Music", "Playlists", "Volume"], RootMenuItem.allCases.map { english.resolve($0.title) })
    }

    func testMovesTheCursorDownWhenNextIsPressed() {
        let page = provider()
        XCTAssertEqual(.invalidate, page.onInput(.next))
        XCTAssertEqual("Music", menu(page).headerText)
    }

    func testMovesTheCursorUpWhenPreviousIsPressed() {
        let page = provider()
        _ = page.onInput(.next)
        XCTAssertEqual(.invalidate, page.onInput(.previous))
        XCTAssertEqual("Weather", menu(page).headerText)
    }

    func testClampsTheCursorAtTheLastItem() {
        let page = provider()
        for _ in 0..<10 { _ = page.onInput(.next) }
        XCTAssertEqual(RootMenuItem.allCases.count - 1, page.selectionIndex)
    }

    func testClampsTheCursorAtTheFirstItem() {
        let page = provider()
        _ = page.onInput(.previous)
        XCTAssertEqual(0, page.selectionIndex)
    }

    func testHidesTheUpArrowOnTheFirstItemAndTheDownArrowOnTheLastItem() {
        let page = provider()
        let first = menu(page)
        XCTAssertEqual(.icNone, first.upActionIconId)
        XCTAssertEqual(.menuArrowDown, first.downActionIconId)

        for _ in 0..<10 { _ = page.onInput(.next) }
        let last = menu(page)
        XCTAssertEqual(.menuArrowUp, last.upActionIconId)
        XCTAssertEqual(.icNone, last.downActionIconId)
        XCTAssertEqual(.menuArrowRight, last.rightActionIconId)
    }

    func testPushesTheMusicPageWhenSelectIsPressedOnTheMusicEntry() {
        let page = provider()
        moveTo(.music, page)

        let action = page.onInput(.select)

        XCTAssertEqual("music", action.page?.name)
        XCTAssertEqual([.music], built.value)
    }

    func testRoutesMusicToTheLoadingPageWhenColdAndTheLivePageWhenPlaying() {
        let music = FakeMusic(playing: false)
        let page = provider(music: music, loading: { StubPage("loading") })
        moveTo(.music, page)

        XCTAssertEqual("loading", page.onInput(.select).page?.name)
        music.set(playing: true)
        XCTAssertEqual("music", page.onInput(.select).page?.name)
    }

    func testResetsToTheRootWhenMenuIsPressed() {
        XCTAssertEqual(.reset, provider().onInput(.menu))
    }

    func testRetainsItsStateWhenResumed() {
        XCTAssertEqual(.retain, provider().onResumeBehavior)
    }

    func testRendersStaticIconAndNoTextOnTheVolumeItem() {
        let page = provider()
        moveTo(.volume, page)
        let frame = menu(page)
        XCTAssertEqual(.volume, frame.contentIconId)
        XCTAssertEqual("", frame.contentTextLine1)
        XCTAssertEqual("", frame.contentTextLine2)
    }

    func testPushesTheVolumePageWhenSelectIsPressedOnTheVolumeItem() {
        let page = provider()
        moveTo(.volume, page)
        XCTAssertEqual("volume", page.onInput(.select).page?.name)
    }

    // MARK: Weather entry

    func testRendersTheWeatherIconAndTemperatureWhenAReadingIsAvailable() {
        let page = provider(weather: FakeWeather(
            WeatherPageModel(locationName: "Valencia", temperature: 28, caption: "Clear sky", condition: .sunny)
        ))
        let frame = menu(page)
        XCTAssertEqual(.weatherSunny, frame.contentIconId)
        XCTAssertEqual("28°C", frame.contentTextLine1)
        XCTAssertEqual(.menuArrowRight, frame.rightActionIconId)
    }

    func testRendersNoWeatherButKeepsTheRightArrowWithoutAReading() {
        let frame = menu(provider(weather: FakeWeather()))
        XCTAssertEqual(.noWeather, frame.contentIconId)
        XCTAssertEqual("", frame.contentTextLine1)
        XCTAssertEqual(.menuArrowRight, frame.rightActionIconId)
    }

    func testOpensTheWeatherPageWithoutAReadingSoTheRiderCanAskForOne() {
        let page = provider(weather: FakeWeather())
        XCTAssertEqual("weather", page.onInput(.select).page?.name)
    }

    func testMirrorKeepsTheOpenZoneEnabledOnTheWeatherEntryWithoutAReading() {
        let mirror = provider(weather: FakeWeather()).mirror()
        XCTAssertEqual(true, mirror.action(at: .primary)?.enabled)
    }

    // MARK: Music entry

    func testRendersTheActiveMusicIconWhenPlayingWithoutTrackMetadata() {
        let page = provider(music: FakeMusic(playing: true))
        moveTo(.music, page)
        let frame = menu(page)
        XCTAssertEqual(.activeMusic, frame.contentIconId)
        XCTAssertEqual("", frame.contentTextLine1)
    }

    func testRendersTheFeatureIconWhileNothingPlays() {
        let page = provider(music: FakeMusic(playing: false, title: "Ride", artist: "Ana"))
        moveTo(.music, page)
        let frame = menu(page)
        XCTAssertEqual(.music, frame.contentIconId)
        XCTAssertEqual("", frame.contentTextLine1)
    }

    func testKeepsTheIconWhenATrackHasNoArtist() {
        let page = provider(music: FakeMusic(playing: true, title: "Ride"))
        moveTo(.music, page)
        let frame = menu(page)
        XCTAssertEqual("Ride", frame.contentTextLine1)
        XCTAssertEqual(.icNone, frame.contentIconId, "A playing title replaces the icon")
    }

    func testNeverSendsAContentIconTogetherWithASecondContentLine() {
        let page = provider(music: FakeMusic(playing: true, title: "Ride", artist: "Ana"), weather: FakeWeather(viGo))
        for _ in RootMenuItem.allCases {
            let frame = menu(page)
            if !(frame.contentTextLine2 ?? "").isEmpty {
                XCTAssertEqual(.icNone, frame.contentIconId)
                XCTAssertNil(frame.contentIconTintColorId, "The tint goes with the icon")
            }
            _ = page.onInput(.next)
        }
    }

    // MARK: Wire

    func testTintsEveryIconItProjectsSoTheDashKeepsTheFieldOffsets() {
        let page = provider(music: FakeMusic(playing: true, title: "Ride", artist: "Ana"), weather: FakeWeather(viGo))
        for item in RootMenuItem.allCases {
            let frame = menu(page)
            let pairs: [(String, IconId, ColorId?)] = [
                ("up", frame.upActionIconId, frame.upActionIconTintColorId),
                ("down", frame.downActionIconId, frame.downActionIconTintColorId),
                ("left", frame.leftActionIconId, frame.leftActionIconTintColorId),
                ("right", frame.rightActionIconId, frame.rightActionIconTintColorId),
                ("content", frame.contentIconId, frame.contentIconTintColorId),
            ]
            for (name, icon, tint) in pairs {
                XCTAssertEqual(icon != .icNone, tint != nil, "\(item): the \(name) tint must be present exactly when its icon is")
            }
            _ = page.onInput(.next)
        }
    }

    func testUsesTheStandardTintsForTheArrowsAndTheContentIcon() {
        let page = provider()
        _ = page.onInput(.next) // Music: up, down, right and a content icon are all shown.

        let frame = menu(page, 0x10)
        XCTAssertEqual(.pureBlack, frame.upActionIconTintColorId)
        XCTAssertEqual(.pureBlack, frame.downActionIconTintColorId)
        XCTAssertEqual(.pureBlack, frame.rightActionIconTintColorId)
        XCTAssertEqual(.pureWhite, frame.contentIconTintColorId)
    }

    /// A playing track with an artist must not shift the fields after the arrows.
    func testEncodesTheMusicItemWithATrackTitleWithoutShiftingTheFieldsAfterTheArrows() throws {
        let page = provider(music: FakeMusic(playing: true, title: "Ride", artist: "Ana"))
        moveTo(.music, page)

        let encoded = try page.render(requestId: 0x2A).encode()

        let expected: [UInt8] = [
            0x01, 0x2A, // MYSTERY_BOX, requestId
            UInt8(ColorId.orange.id), // header background
            0x05, 0x4D, 0x75, 0x73, 0x69, 0x63, 0x00, // "Music" + PURE_WHITE
            0x01, // bodyType MENU
            UInt8(ColorId.orangeLight.id), // body background
            UInt8(IconId.menuArrowUp.id), UInt8(ColorId.pureBlack.id),
            UInt8(IconId.menuArrowDown.id), UInt8(ColorId.pureBlack.id),
            UInt8(IconId.icNone.id), // left arrow hidden, tint omitted
            UInt8(IconId.menuArrowRight.id), UInt8(ColorId.pureBlack.id),
            UInt8(IconId.icNone.id), // content icon yields to the track title, tint omitted
            0x04, 0x52, 0x69, 0x64, 0x65, UInt8(ColorId.pureWhite.id), // "Ride"
            0x03, 0x41, 0x6E, 0x61, UInt8(ColorId.greyLight.id), // "Ana"
        ]
        XCTAssertEqual(expected, [UInt8](encoded))
        XCTAssertEqual(
            [0x01, 0x2A, 0x0E, 0x05, 0x4D, 0x75, 0x73, 0x69, 0x63, 0x00, 0x01, 0x0D, 0x03, 0x01, 0x04, 0x01, 0x00,
             0x02, 0x01, 0x00, 0x04, 0x52, 0x69, 0x64, 0x65, 0x00, 0x03, 0x41, 0x6E, 0x61, 0x10],
            [UInt8](encoded),
            "Golden vector"
        )
    }

    func testPaintsEachItemWithItsFeatureColourPair() {
        let expected: [RootMenuItem: (ColorId, ColorId)] = [
            .weather: (.grey, .greyLight),
            .music: (.orange, .orangeLight),
            .playlists: (.orange, .orangeLight),
            .volume: (.grey, .greyLight),
        ]
        let page = provider()
        for item in RootMenuItem.allCases {
            let frame = menu(page)
            XCTAssertEqual(expected[item]?.0, frame.headerBgColorId, "\(item) header background")
            XCTAssertEqual(expected[item]?.1, frame.bodyBgColorId, "\(item) body background")
            XCTAssertNotEqual(.pureBlack, frame.headerBgColorId)
            XCTAssertNotEqual(.pureBlack, frame.bodyBgColorId)
            _ = page.onInput(.next)
        }
    }

    // MARK: Mirror

    func testMirrorsTheFourCarouselActions() {
        let mirror = provider(weather: FakeWeather(viGo)).mirror()
        XCTAssertEqual(
            [
                MirrorAction(.carouselPrevious, .previous, .up),
                MirrorAction(.carouselNext, .next, .down),
                MirrorAction(.open, .select, .primary),
                MirrorAction(.openRootMenu, .menu, .header),
            ],
            mirror.actions
        )
        XCTAssertEqual(.menu, mirror.kind)
        XCTAssertEqual(MirrorMenuPosition(index: 0, count: 4), mirror.menuPosition)
    }

    func testDeclaresNoVolumeActions() {
        let functions = provider().mirror().actions.flatMap { [$0.functionId] + $0.aliases }
        XCTAssertFalse(functions.contains(.volumeUp))
        XCTAssertFalse(functions.contains(.volumeDown))
        XCTAssertFalse(functions.contains(.volumeMute), "Nothing to play or pause without a player")
    }

    func testLongDownTogglesPlayPauseOnEveryEntry() {
        let music = FakeMusic(playing: true, playlists: makePlaylists("Ride"))
        let page = provider(music: music)
        XCTAssertEqual(MirrorAction(.pause, .volumeMute, .right), page.mirror().action(at: .right))
        for _ in RootMenuItem.allCases {
            XCTAssertEqual(.none, page.onInput(.volumeMute))
            _ = page.onInput(.next)
        }
        XCTAssertEqual(["toggle", "toggle", "toggle", "toggle"], music.calls.value)
    }

    // MARK: Playlists entry

    func testThePlaylistsEntryShowsItsIconAndOpensItsPage() {
        let page = provider(music: FakeMusic(playlists: makePlaylists("Ride")))
        moveTo(.playlists, page)
        let frame = menu(page)
        XCTAssertEqual("Playlists", frame.headerText)
        XCTAssertEqual(.music, frame.contentIconId)
        XCTAssertEqual("", frame.contentTextLine1)
        XCTAssertEqual(.menuArrowRight, frame.rightActionIconId)
        XCTAssertEqual("playlists", page.onInput(.select).page?.name)
    }

    func testThePlaylistsEntryDoesNotOpenWithoutPlaylists() {
        let page = provider(music: FakeMusic())
        moveTo(.playlists, page)
        XCTAssertEqual(.icNone, menu(page).rightActionIconId)
        XCTAssertEqual(false, page.mirror().action(at: .primary)?.enabled)
        XCTAssertEqual(.none, page.onInput(.select))
        XCTAssertEqual([], built.value)
    }

    func testMirrorsTheProjectedHeaderAndContentLinesOfTheSelectedEntry() {
        let page = provider(weather: FakeWeather(viGo))
        let mirror = page.mirror()
        XCTAssertEqual("Weather", mirror.title)
        XCTAssertEqual(["21°C"], mirror.lines)
        XCTAssertEqual(.weatherSunAndCloud, mirror.contentIcon)
    }

    func testMirrorsNoContentLinesOnAnEntryThatProjectsNone() {
        let page = provider()
        moveTo(.volume, page)
        XCTAssertEqual([], page.mirror().lines)
    }

    func testMirroringAndRenderingTheCarouselBuildNoPage() {
        let page = provider()
        _ = page.mirror()
        _ = page.render(requestId: 1)
        XCTAssertEqual([], built.value)
    }

    func testSelectBuildsExactlyOnePage() {
        let page = provider()
        _ = page.onInput(.select)
        XCTAssertEqual([.weather], built.value)
    }

    // MARK: Live layout

    func testTheStoredOrderIsTheCarouselOrder() {
        let page = provider(entries: { [.music, .weather] })
        XCTAssertEqual("Music", menu(page).headerText)
        XCTAssertEqual([.music, .weather], page.items)
    }

    func testReorderingKeepsTheCursorOnTheSameEntry() {
        let layout = Locked<[RootMenuItem]>([.weather, .music, .volume])
        let page = provider(entries: { layout.value })
        _ = page.onInput(.next)
        XCTAssertEqual(.music, page.selectedItem)

        layout.mutate { $0 = [.music, .volume, .weather] }

        XCTAssertEqual(.music, page.selectedItem)
        XCTAssertEqual("Music", menu(page).headerText)
    }

    func testHidingTheSelectedEntryLandsOnWhateverTookItsIndex() {
        let layout = Locked<[RootMenuItem]>([.weather, .music, .volume])
        let page = provider(entries: { layout.value })
        _ = page.onInput(.next)

        layout.mutate { $0 = [.weather, .volume] }

        XCTAssertEqual(.volume, page.selectedItem)
    }

    func testHidingTheSelectedLastEntryLandsOnTheNewLastOne() {
        let layout = Locked<[RootMenuItem]>([.weather, .music, .volume])
        let page = provider(entries: { layout.value })
        _ = page.onInput(.next)
        _ = page.onInput(.next)

        layout.mutate { $0 = [.weather, .music] }

        XCTAssertEqual(.music, page.selectedItem)
    }

    func testAnEntryReappearingDoesNotStealTheCursor() {
        let layout = Locked<[RootMenuItem]>([.weather, .music])
        let page = provider(entries: { layout.value })
        _ = page.onInput(.next)

        layout.mutate { $0 = [.volume, .weather, .music] }

        XCTAssertEqual(.music, page.selectedItem)
    }

    func testTheArrowsFollowTheNewLength() {
        let layout = Locked<[RootMenuItem]>([.weather, .music, .volume])
        let page = provider(entries: { layout.value })
        _ = page.onInput(.next)
        XCTAssertEqual(.menuArrowDown, menu(page).downActionIconId)

        layout.mutate { $0 = [.weather, .music] }

        XCTAssertEqual(.icNone, menu(page).downActionIconId)
    }

    func testSelectOpensTheEntryUnderTheCursorAfterAReorder() {
        let layout = Locked<[RootMenuItem]>([.weather, .music, .volume])
        let page = provider(entries: { layout.value })
        layout.mutate { $0 = [.volume, .weather, .music] }
        XCTAssertEqual("volume", page.onInput(.select).page?.name)
    }

    func testAnEmptyLayoutShowsEveryEntry() {
        XCTAssertEqual(RootMenuItem.allCases, provider(entries: { [] }).items)
    }
}

final class MusicPageProviderTests: XCTestCase {

    private let english = EnglishClusterText()

    private func page(_ music: FakeMusic) -> MusicPageProvider {
        MusicPageProvider(music: music, copy: english)
    }

    private func lines(_ music: FakeMusic) -> [String?] {
        let frame = page(music).render(requestId: 1)
        return [frame.contentTextLine1, frame.contentTextLine2]
    }

    func testRendersTheTrackAndTheTrackBlocksOnALiveScreen() {
        let live = page(FakeMusic(playing: true, title: "Bohemian Rhapsody", artist: "Queen")).render(requestId: 42).live
        XCTAssertEqual(42, live?.requestId)
        XCTAssertEqual("Music", live?.headerText)
        XCTAssertEqual("Bohemian Rhapsody", live?.contentTextLine1)
        XCTAssertEqual("Queen", live?.contentTextLine2)
        XCTAssertEqual(.icNone, live?.contentIconId)
        XCTAssertEqual(.liveRetry, live?.leftActionContentIconId)
        XCTAssertEqual(.liveNext, live?.rightActionContentIconId)
    }

    func testPausedTakesThePlaceOfTheArtist() {
        XCTAssertEqual(["Song", "Paused"], lines(FakeMusic(title: "Song", artist: "Artist")))
        XCTAssertEqual(["Song", "Paused"], lines(FakeMusic(title: "Song")))
        XCTAssertEqual(["Song", ""], lines(FakeMusic(playing: true, title: "Song")))
    }

    func testSaysPlayingOrPausedOnOneLineWithoutATitle() {
        XCTAssertEqual(["Playing", ""], lines(FakeMusic(playing: true, artist: "Artist")))
        XCTAssertEqual(["Paused", ""], lines(FakeMusic(artist: "Artist")))
        XCTAssertEqual(["Paused", ""], lines(FakeMusic(title: "")))
    }

    func testTheHeaderNamesTheSource() {
        XCTAssertEqual("Spotify", page(FakeMusic(source: "Spotify")).render(requestId: 1).headerText)
        XCTAssertEqual("Songs for the r...", page(FakeMusic(source: "Songs for the road home")).render(requestId: 1).headerText)
        XCTAssertEqual("Music", page(FakeMusic(source: " ")).render(requestId: 1).headerText)
    }

    func testBackAndSelectChangeTrackWithAndWithoutAVolumeControl() {
        for volume in [FakeVolume(), nil] {
            let music = FakeMusic(volume: volume)
            let page = page(music)
            XCTAssertEqual(.none, page.onInput(.back))
            XCTAssertEqual(.none, page.onInput(.select))
            XCTAssertEqual(["previous", "next"], music.calls.value)
        }
    }

    func testLongDownTogglesPlayPauseWithAndWithoutAVolumeControl() {
        for volume in [FakeVolume(), nil] {
            let music = FakeMusic(volume: volume)
            XCTAssertEqual(.none, page(music).onInput(.volumeMute))
            XCTAssertEqual(["toggle"], music.calls.value)
            XCTAssertEqual([], volume?.calls.value ?? [])
        }
    }

    func testTheVerticalKeysAndTheirAliasesAdjustTheVolume() {
        let volume = FakeVolume()
        let music = FakeMusic(volume: volume)
        let page = page(music)
        for functionId in [FunctionId.previous, .volumeUp, .next, .volumeDown] {
            XCTAssertEqual(.none, page.onInput(functionId))
        }
        XCTAssertEqual(["up", "up", "down", "down"], volume.calls.value)
        XCTAssertEqual([], music.calls.value)
    }

    func testWithoutAVolumeControlTheVerticalKeysDoNothing() {
        let music = FakeMusic()
        let page = page(music)
        for functionId in [FunctionId.previous, .volumeUp, .next, .volumeDown] {
            XCTAssertEqual(.none, page.onInput(functionId))
        }
        XCTAssertEqual([], music.calls.value)
    }

    func testMenuResetsToTheRootMenu() {
        XCTAssertEqual(.reset, page(FakeMusic()).onInput(.menu))
    }

    func testRetainsStateOnResume() {
        XCTAssertEqual(.retain, page(FakeMusic()).onResumeBehavior)
    }

    func testMirrorDeclaresOneZonePerReachableButton() {
        XCTAssertEqual(
            [
                MirrorAction(.play, .volumeMute, .primary),
                MirrorAction(.previousTrack, .back, .left),
                MirrorAction(.nextTrack, .select, .right),
                MirrorAction(.volumeUp, .previous, .up, aliases: [.volumeUp]),
                MirrorAction(.volumeDown, .next, .down, aliases: [.volumeDown]),
                MirrorAction(.openRootMenu, .menu, .header),
            ],
            page(FakeMusic(volume: FakeVolume())).mirror().actions
        )
    }

    func testMirrorWithoutAVolumeControlHasNoVerticalZones() {
        XCTAssertEqual(
            [
                MirrorAction(.pause, .volumeMute, .primary),
                MirrorAction(.previousTrack, .back, .left),
                MirrorAction(.nextTrack, .select, .right),
                MirrorAction(.openRootMenu, .menu, .header),
            ],
            page(FakeMusic(playing: true)).mirror().actions
        )
    }

    func testTakesTheHeaderAndTheStateLinesFromTheResolver() {
        let copy = ClusterText { "<\($0)>" }
        let playing = MusicPageProvider(music: FakeMusic(playing: true), copy: copy).render(requestId: 1)
        XCTAssertEqual("<\(ClusterToken.headerMusic)>", playing.headerText)
        XCTAssertEqual("<\(ClusterToken.musicPlaying)>", playing.contentTextLine1)
        let paused = MusicPageProvider(music: FakeMusic(title: "Song"), copy: copy).render(requestId: 1)
        XCTAssertEqual("<\(ClusterToken.musicPaused)>", paused.contentTextLine2)
    }
}

final class VolumePageProviderTests: XCTestCase {

    private let english = EnglishClusterText()

    func testRendersThePercentageAndTheDiscreteIconLevels() {
        let volume = FakeVolume()
        let page = VolumePageProvider(volume: volume, copy: english)
        let cases: [(Int, IconId)] = [
            (0, .volumeLevel0), (15, .volumeLevel1), (35, .volumeLevel2),
            (55, .volumeLevel3), (75, .volumeLevel4), (95, .volumeLevel5),
        ]
        for (percent, icon) in cases {
            volume.level = MusicVolumeLevel(percent: percent)
            let live = page.render(requestId: 1).live
            XCTAssertEqual(icon, live?.contentIconId, "\(percent)%")
            XCTAssertEqual("\(percent)%", live?.contentTextLine1)
            XCTAssertEqual(.grey, live?.headerBgColorId)
        }
    }

    func testRendersMuteWithLevelZeroAndMuteText() {
        let volume = FakeVolume()
        volume.level = MusicVolumeLevel(percent: 80, isMuted: true)
        let live = VolumePageProvider(volume: volume, copy: english).render(requestId: 10).live
        XCTAssertEqual(.volumeLevel0, live?.contentIconId)
        XCTAssertEqual("Mute", live?.contentTextLine1)
    }

    func testBackPopsAndMenuResets() {
        let page = VolumePageProvider(volume: FakeVolume(), copy: english)
        XCTAssertEqual(.pop, page.onInput(.back))
        XCTAssertEqual(.reset, page.onInput(.menu))
    }

    func testPreviousAndVolumeUpRaise() {
        let volume = FakeVolume()
        let page = VolumePageProvider(volume: volume, copy: english)
        XCTAssertEqual(.none, page.onInput(.previous))
        XCTAssertEqual(.none, page.onInput(.volumeUp))
        XCTAssertEqual(["up", "up"], volume.calls.value)
    }

    func testNextAndVolumeDownLower() {
        let volume = FakeVolume()
        let page = VolumePageProvider(volume: volume, copy: english)
        _ = page.onInput(.next)
        _ = page.onInput(.volumeDown)
        XCTAssertEqual(["down", "down"], volume.calls.value)
    }

    func testSelectTogglesMuteAndLongDownTogglesPlayPause() {
        let volume = FakeVolume()
        let music = FakeMusic(volume: volume)
        let page = VolumePageProvider(volume: volume, music: music, copy: english)
        XCTAssertEqual(.none, page.onInput(.select))
        XCTAssertEqual(["mute"], volume.calls.value)
        XCTAssertEqual([], music.calls.value)
        XCTAssertEqual(.none, page.onInput(.volumeMute))
        XCTAssertEqual(["mute"], volume.calls.value)
        XCTAssertEqual(["toggle"], music.calls.value)
    }

    func testWithoutAPlayerLongDownDoesNothing() {
        let volume = FakeVolume()
        let page = VolumePageProvider(volume: volume, copy: english)
        XCTAssertEqual(.none, page.onInput(.volumeMute))
        XCTAssertEqual([], volume.calls.value)
        XCTAssertNil(page.mirror().action(at: .right))
    }

    func testMirrorDeclaresTheSixZonesOfTheVolumePage() {
        let volume = FakeVolume()
        let mirror = VolumePageProvider(volume: volume, music: FakeMusic(volume: volume), copy: english).mirror()
        XCTAssertEqual(
            [
                MirrorAction(.volumeUp, .previous, .up, aliases: [.volumeUp]),
                MirrorAction(.volumeDown, .next, .down, aliases: [.volumeDown]),
                MirrorAction(.volumeMute, .select, .primary),
                MirrorAction(.goBack, .back, .left),
                MirrorAction(.play, .volumeMute, .right),
                MirrorAction(.openRootMenu, .menu, .header),
            ],
            mirror.actions
        )
        XCTAssertTrue(mirror.actions.allSatisfy(\.enabled))
    }

    func testMirrorFollowsTheMutedState() {
        let volume = FakeVolume()
        let page = VolumePageProvider(volume: volume, copy: english)
        volume.level = MusicVolumeLevel(percent: 40, isMuted: true)
        XCTAssertEqual(["Mute"], page.mirror().lines)
    }

    func testTakesTheHeaderAndTheMutedLineFromTheResolver() {
        let volume = FakeVolume()
        volume.level = MusicVolumeLevel(percent: 40, isMuted: true)
        let live = VolumePageProvider(volume: volume, copy: ClusterText { "<\($0)>" }).render(requestId: 1).live
        XCTAssertEqual("<\(ClusterToken.headerVolume)>", live?.headerText)
        XCTAssertEqual("<\(ClusterToken.volumeMute)>", live?.contentTextLine1)
    }
}
