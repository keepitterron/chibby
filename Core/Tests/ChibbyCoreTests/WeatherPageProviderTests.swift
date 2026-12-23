// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class WeatherPageProviderTests: XCTestCase {

    private let english = EnglishClusterText()
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func page(_ weather: FakeWeather? = FakeWeather(), music: FakeMusic? = nil, copy: (any ClusterTextResolver)? = nil) -> WeatherPageProvider {
        let now = self.now
        return WeatherPageProvider(source: weather, music: music, copy: copy ?? english, now: { now })
    }

    func testRendersTheReadingWithTemperatureConditionAndLocation() {
        let weather = FakeWeather(WeatherPageModel(locationName: "Barcelona", temperature: 25, caption: "Clear", condition: .sunny))
        let live = page(weather).render(requestId: 301).live

        XCTAssertEqual(301, live?.requestId)
        XCTAssertEqual("Weather", live?.headerText)
        XCTAssertEqual(.grey, live?.headerBgColorId)
        XCTAssertEqual("25°C Clear", live?.contentTextLine1)
        XCTAssertEqual("Barcelona", live?.contentTextLine2)
        XCTAssertEqual(.icNone, live?.contentIconId, "The location line takes the place of the icon")
        XCTAssertEqual(.liveCancelTwoButtons, live?.leftActionContentIconId)
    }

    func testRendersTheStandbyScreenWithoutAReading() {
        let live = page().render(requestId: 302).live

        XCTAssertEqual(302, live?.requestId)
        XCTAssertEqual("Weather", live?.headerText)
        XCTAssertEqual(.grey, live?.headerBgColorId)
        XCTAssertEqual(.noWeather, live?.contentIconId)
        XCTAssertEqual("No Data", live?.contentTextLine1)
        XCTAssertEqual("", live?.contentTextLine2)
    }

    func testRendersTheStandbyScreenWithNoSourceAtAll() {
        XCTAssertEqual(.noWeather, page(nil).render(requestId: 1).live?.contentIconId)
    }

    func testAnEmptyCaptionLeavesNoTrailingSpace() {
        let weather = FakeWeather(WeatherPageModel(locationName: "Vigo", temperature: 9, caption: "", condition: .unknown))
        XCTAssertEqual("9°C", page(weather).render(requestId: 1).live?.contentTextLine1)
    }

    func testEveryConditionKeepsItsIcon() {
        let expected: [WeatherPageCondition: IconId] = [
            .sunny: .weatherSunny, .clear: .weatherClear, .cloudy: .weatherCloudy,
            .sunAndCloud: .weatherSunAndCloud, .rain: .weatherRain, .storm: .weatherStorm,
            .snow: .weatherSnow, .fog: .weatherFog, .unknown: .weatherClear,
        ]
        for (condition, icon) in expected {
            XCTAssertEqual(icon, condition.iconId, "\(condition) keeps its icon")
        }
        XCTAssertEqual(9, WeatherPageCondition.allCases.count)
    }

    func testBackPopsAndMenuResets() {
        XCTAssertEqual(.pop, page().onInput(.back))
        XCTAssertEqual(.reset, page().onInput(.menu))
    }

    func testSelectAsksTheSourceForAFreshReading() {
        let weather = FakeWeather(viGo)
        XCTAssertEqual(.none, page(weather).onInput(.select))
        XCTAssertEqual(1, weather.refreshes.value)
    }

    func testTheVerticalKeysDriveTheVolume() {
        let volume = FakeVolume()
        let page = page(music: FakeMusic(volume: volume))
        _ = page.onInput(.previous)
        _ = page.onInput(.volumeUp)
        _ = page.onInput(.next)
        _ = page.onInput(.volumeDown)
        XCTAssertEqual(["up", "up", "down", "down"], volume.calls.value)
    }

    func testLongDownTogglesPlayPause() {
        let volume = FakeVolume()
        let music = FakeMusic(volume: volume)
        XCTAssertEqual(.none, page(music: music).onInput(.volumeMute))
        XCTAssertEqual(["toggle"], music.calls.value)
        XCTAssertEqual([], volume.calls.value)
    }

    func testWithoutAVolumeControlTheVerticalKeysDoNothing() {
        let music = FakeMusic()
        let page = page(music: music)
        XCTAssertEqual(.none, page.onInput(.previous))
        XCTAssertEqual(.none, page.onInput(.next))
        XCTAssertEqual([], music.calls.value)
        XCTAssertNil(page.mirror().action(at: .up))
        XCTAssertNil(page.mirror().action(at: .down))
        XCTAssertEqual(MirrorAction(.play, .volumeMute, .right), page.mirror().action(at: .right))
    }

    func testRetainsStateOnResume() {
        XCTAssertEqual(.retain, page().onResumeBehavior)
    }

    func testMirrorDeclaresRefreshBackTheVolumeBlockAndTheWayOut() {
        let mirror = page(FakeWeather(viGo), music: FakeMusic(playing: true, volume: FakeVolume())).mirror()
        XCTAssertEqual(
            [
                MirrorAction(.refreshWeather, .select, .primary),
                MirrorAction(.goBack, .back, .left),
                MirrorAction(.volumeUp, .previous, .up, aliases: [.volumeUp]),
                MirrorAction(.volumeDown, .next, .down, aliases: [.volumeDown]),
                MirrorAction(.pause, .volumeMute, .right),
                MirrorAction(.openRootMenu, .menu, .header),
            ],
            mirror.actions
        )
    }

    func testMirrorDeclaresTheSameActionsOnStandby() {
        XCTAssertEqual(page(FakeWeather(viGo)).mirror().actions, page(FakeWeather()).mirror().actions)
    }

    func testMirrorTwinsTheProjectedFrame() {
        let mirror = page(FakeWeather(viGo)).mirror()
        XCTAssertEqual("Weather", mirror.title)
        XCTAssertEqual(["21°C Partly cloudy", "Vigo"], mirror.lines)
        XCTAssertEqual(.grey, mirror.accent)
    }

    func testTakesTheStandbyLinesFromTheResolver() {
        let live = page(copy: ClusterText { "<\($0)>" }).render(requestId: 1).live
        XCTAssertEqual("<\(ClusterToken.headerWeather)>", live?.headerText)
        XCTAssertEqual("<\(ClusterToken.emptyData)>", live?.contentTextLine1)
    }

    func testPaintsTheCaptionTheModelCarries() {
        let weather = FakeWeather(WeatherPageModel(locationName: "Vigo", temperature: 12, caption: "Lluvia", condition: .rain))
        XCTAssertEqual("12°C Lluvia", page(weather).render(requestId: 1).live?.contentTextLine1)
    }

    func testTheForecastIsBuiltWhenAskedAsOfNow() {
        let weather = FakeWeather()
        let page = page(weather)
        XCTAssertEqual([], page.forecast())

        weather.currentWeather = viGo
        XCTAssertEqual([.locality("Vigo"), .current(condition: .sunAndCloud, temperature: 21)], page.forecast())
    }
}

final class WeatherForecastScriptTests: XCTestCase {

    private let hour: TimeInterval = 3600
    private let epoch = Date(timeIntervalSince1970: 0)

    private func reading(locality: String = "Vigo", slots: [WeatherPageSlot] = []) -> WeatherPageModel {
        WeatherPageModel(locationName: locality, temperature: 21, caption: "Partly cloudy", condition: .sunAndCloud, hourly: slots)
    }

    private func slot(_ atHour: Double, _ temperature: Int, _ condition: WeatherPageCondition) -> WeatherPageSlot {
        WeatherPageSlot(time: epoch.addingTimeInterval(atHour * hour), temperature: temperature, condition: condition)
    }

    func testTheScriptOpensWithTheLocality() {
        XCTAssertEqual(.locality("Vigo"), WeatherForecastScript.lines(for: reading(), now: epoch).first)
    }

    func testAReadingWithNoLocalityOpensWithTheCurrentLine() {
        XCTAssertEqual(
            .current(condition: .sunAndCloud, temperature: 21),
            WeatherForecastScript.lines(for: reading(locality: ""), now: epoch).first
        )
    }

    func testTheCurrentLineSaysTheConditionAndTheTemperature() {
        XCTAssertEqual(.current(condition: .sunAndCloud, temperature: 21), WeatherForecastScript.lines(for: reading(), now: epoch)[1])
    }

    func testThereIsOneLinePerForecastSlot() {
        let script = WeatherForecastScript.lines(
            for: reading(slots: [slot(3, 18, .rain), slot(6, 16, .storm), slot(9, 14, .cloudy)]),
            now: epoch
        )
        XCTAssertEqual(5, script.count)
        for line in script.dropFirst(2) {
            guard case .slot = line else { return XCTFail("\(line) is not a forecast line") }
        }
    }

    func testEachLineSaysHowManyHoursAwayItsSlotIs() {
        let script = WeatherForecastScript.lines(for: reading(slots: [slot(3, 18, .rain), slot(6, 16, .storm)]), now: epoch)
        XCTAssertEqual(.slot(hoursFromNow: 3, condition: .rain, temperature: 18), script[2])
        XCTAssertEqual(.slot(hoursFromNow: 6, condition: .storm, temperature: 16), script[3])
    }

    func testTheHourCountIsRoundedToWholeHours() {
        let script = WeatherForecastScript.lines(
            for: reading(slots: [slot(3, 18, .rain)]),
            now: epoch.addingTimeInterval(2 * 60)
        )
        XCTAssertEqual(.slot(hoursFromNow: 3, condition: .rain, temperature: 18), script[2])
    }

    func testAReadingWithNoSlotsStillSaysTheLocalityAndTheCurrentWeather() {
        XCTAssertEqual(
            [.locality("Vigo"), .current(condition: .sunAndCloud, temperature: 21)],
            WeatherForecastScript.lines(for: reading(), now: epoch)
        )
    }

    func testASlotThatHasAlreadyPassedIsNotSaid() {
        let script = WeatherForecastScript.lines(
            for: reading(slots: [slot(3, 18, .rain), slot(6, 16, .storm)]),
            now: epoch.addingTimeInterval(4 * hour)
        )
        XCTAssertEqual(3, script.count)
        XCTAssertEqual(.slot(hoursFromNow: 2, condition: .storm, temperature: 16), script[2])
    }

    func testANilReadingSaysNothing() {
        XCTAssertEqual([], WeatherForecastScript.lines(for: nil, now: epoch))
    }
}

/// The presets the weather and volume pages paint with, pinned byte for byte.
final class ChibbyLiveScreenPresetsTests: XCTestCase {

    private var featureScreens: [(String, ProjectionFrame.LiveScreen)] {
        [
            ("volume", LiveScreenPresets.volume(requestId: 1, header: "Volume", mutedText: "Mute", percent: 40, isMuted: false)),
            ("weather", LiveScreenPresets.weather(requestId: 1, header: "Weather", temperatureAndCondition: "18C Cloudy", location: "Vigo")),
            ("weather without location", LiveScreenPresets.weather(requestId: 1, header: "Weather", temperatureAndCondition: "18C Cloudy", location: "")),
            ("weatherStandby", LiveScreenPresets.weatherStandby(requestId: 1, header: "Weather", empty: "No Data")),
        ]
    }

    func testGoldenVectorWeather() throws {
        let encoded = try LiveScreenPresets.weather(
            requestId: 0x07, header: "Weather", temperatureAndCondition: "21°C Partly cloudy", location: "Vigo"
        ).encode()
        XCTAssertEqual(
            [
                0x01, 0x07, 0x11, 0x07, 0x57, 0x65, 0x61, 0x74, 0x68, 0x65, 0x72, 0x00,
                0x02, 0x11,
                0x01, 0x01, 0x08, 0x00, 0x10, // left: arrow, black, cancel, white, grey light
                0x02, 0x01, 0x06, 0x00, 0x10, // right: arrow, black, retry, white, grey light
                0x12, 0x00, // content grey dark, no content icon
                0x13, 0x32, 0x31, 0xC2, 0xB0, 0x43, 0x20, 0x50, 0x61, 0x72, 0x74, 0x6C, 0x79, 0x20, 0x63, 0x6C, 0x6F,
                0x75, 0x64, 0x79, 0x00,
                0x04, 0x56, 0x69, 0x67, 0x6F, 0x00,
            ],
            [UInt8](encoded)
        )
    }

    func testGoldenVectorWeatherStandby() throws {
        let encoded = try LiveScreenPresets.weatherStandby(requestId: 0x08, header: "Weather", empty: "No Data").encode()
        XCTAssertEqual(
            [
                0x01, 0x08, 0x11, 0x07, 0x57, 0x65, 0x61, 0x74, 0x68, 0x65, 0x72, 0x00,
                0x02, 0x11,
                0x00, 0x00, // no action blocks
                0x12, 0x5B, 0x00, // content grey dark, NO_WEATHER, white
                0x07, 0x4E, 0x6F, 0x20, 0x44, 0x61, 0x74, 0x61, 0x00,
                0x00,
            ],
            [UInt8](encoded)
        )
    }

    func testGoldenVectorVolume() throws {
        let encoded = try LiveScreenPresets.volume(requestId: 0x09, header: "Volume", mutedText: "Mute", percent: 42, isMuted: false).encode()
        XCTAssertEqual(
            [
                0x01, 0x09, 0x11, 0x06, 0x56, 0x6F, 0x6C, 0x75, 0x6D, 0x65, 0x00,
                0x02, 0x11,
                0x03, 0x01, 0x0A, 0x00, 0x10, // left: up arrow, black, volume down, white, grey light
                0x04, 0x01, 0x0B, 0x00, 0x10, // right: down arrow, black, volume up, white, grey light
                0x12, 0x79, 0x00, // content grey dark, VOLUME_LEVEL_3, white
                0x03, 0x34, 0x32, 0x25, 0x00,
                0x00,
            ],
            [UInt8](encoded)
        )
    }

    func testTakesTheHeaderAndTheStandbyLinesFromTheCaller() {
        XCTAssertEqual("HEADER", LiveScreenPresets.volume(requestId: 1, header: "HEADER", mutedText: "MUTED", percent: 42, isMuted: false).headerText)
        XCTAssertEqual("HEADER", LiveScreenPresets.weather(requestId: 1, header: "HEADER", temperatureAndCondition: "20C Clear", location: "Vigo").headerText)
        let standby = LiveScreenPresets.weatherStandby(requestId: 1, header: "HEADER", empty: "EMPTY")
        XCTAssertEqual("HEADER", standby.headerText)
        XCTAssertEqual("EMPTY", standby.contentTextLine1)
    }

    func testPointsTheVolumeArrowsTheWayTheThumbMoves() {
        let frame = LiveScreenPresets.volume(requestId: 1, header: "Volume", mutedText: "Mute", percent: 42, isMuted: false)
        XCTAssertEqual(.liveArrowUp, frame.leftActionIconId)
        XCTAssertEqual(.liveVolumeDown, frame.leftActionContentIconId)
        XCTAssertEqual(.liveArrowDown, frame.rightActionIconId)
        XCTAssertEqual(.liveVolumeUp, frame.rightActionContentIconId)
    }

    func testKeepsThePercentageAndLeavesTheMuteWordToTheCaller() {
        XCTAssertEqual("42%", LiveScreenPresets.volume(requestId: 1, header: "H", mutedText: "MUTED", percent: 42, isMuted: false).contentTextLine1)
        XCTAssertEqual("MUTED", LiveScreenPresets.volume(requestId: 1, header: "H", mutedText: "MUTED", percent: 42, isMuted: true).contentTextLine1)
    }

    func testWeatherConfiguresCancelAndRetry() {
        let frame = LiveScreenPresets.weather(requestId: 1, header: "Weather", temperatureAndCondition: "20°C Clear", location: "Vigo")
        XCTAssertEqual(.liveArrowLeft, frame.leftActionIconId)
        XCTAssertEqual(.pureBlack, frame.leftActionIconTintColorId)
        XCTAssertEqual(.liveCancelTwoButtons, frame.leftActionContentIconId)
        XCTAssertEqual(.pureWhite, frame.leftActionContentIconTintColorId)
        XCTAssertEqual(.greyLight, frame.leftActionBgColorId)
        XCTAssertEqual(.liveArrowRight, frame.rightActionIconId)
        XCTAssertEqual(.pureBlack, frame.rightActionIconTintColorId)
        XCTAssertEqual(.liveRetry, frame.rightActionContentIconId)
        XCTAssertEqual(.pureWhite, frame.rightActionContentIconTintColorId)
        XCTAssertEqual(.greyLight, frame.rightActionBgColorId)
    }

    func testPaintsTheBodyWithTheHeaderColourAndTheContentWithItsDarkShade() {
        for (name, screen) in featureScreens {
            XCTAssertEqual(screen.headerBgColorId, screen.bodyBgColorId, name)
            XCTAssertEqual(.greyDark, screen.contentBgColorId, name)
        }
    }

    func testTintsEveryActionArrowBlack() {
        for (name, screen) in featureScreens where name != "weatherStandby" {
            let tints = [screen.leftActionIconTintColorId, screen.rightActionIconTintColorId].compactMap { $0 }
            XCTAssertFalse(tints.isEmpty, name)
            XCTAssertTrue(tints.allSatisfy { $0 == .pureBlack }, name)
        }
    }

    func testNeverSendsAContentIconTogetherWithASecondLine() {
        for (name, screen) in featureScreens where !(screen.contentTextLine2 ?? "").isEmpty {
            XCTAssertEqual(.icNone, screen.contentIconId, name)
            XCTAssertNil(screen.contentIconTintColorId, name)
        }
    }

    func testNeverSendsAWeatherConditionIconOnALiveScreen() {
        let conditions = Set(WeatherPageCondition.allCases.map(\.iconId))
        for (name, screen) in featureScreens {
            XCTAssertFalse(conditions.contains(screen.contentIconId), name)
        }
    }

    func testSendsTheForecastIconOnAWeatherScreenWithoutALocation() {
        let screen = LiveScreenPresets.weather(requestId: 1, header: "Weather", temperatureAndCondition: "18C Cloudy", location: "")
        XCTAssertEqual(.forecast, screen.contentIconId)
        XCTAssertEqual(.pureWhite, screen.contentIconTintColorId)
    }
}
