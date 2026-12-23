// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

/// The promises every page makes to the phone: an enabled zone always does something, a press that
/// does something is reachable from exactly one zone, no function and no slot is claimed twice, and
/// the mirror shows the very strings the dash received.
final class PageMirrorContractTests: XCTestCase {

    /// A page with every double it can call, built afresh for each probe.
    private struct Probe {
        let page: any PageProvider
        let calls: () -> Int
    }

    private struct Scenario {
        let label: String
        let probe: () -> Probe
    }

    private static let english = EnglishClusterText()

    private static func musicProbe(playing: Bool, title: String?, volume: Bool) -> Probe {
        let fakeVolume = volume ? FakeVolume() : nil
        let music = FakeMusic(playing: playing, title: title, artist: title == nil ? nil : "Artist", volume: fakeVolume)
        return Probe(page: MusicPageProvider(music: music, copy: english)) {
            music.calls.value.count + (fakeVolume?.calls.value.count ?? 0)
        }
    }

    private static func weatherProbe(reading: WeatherPageModel?, volume: Bool) -> Probe {
        let weather = FakeWeather(reading)
        let fakeVolume = volume ? FakeVolume() : nil
        let music = FakeMusic(volume: fakeVolume)
        return Probe(page: WeatherPageProvider(source: weather, music: music, copy: english)) {
            weather.refreshes.value + music.calls.value.count + (fakeVolume?.calls.value.count ?? 0)
        }
    }

    private static func rootProbe(at item: RootMenuItem) -> Probe {
        let music = FakeMusic(playing: true, title: "Ride", artist: "Ana", playlists: makePlaylists("Ride"))
        let page = RootMenuPageProvider(
            music: music,
            weather: FakeWeather(viGo),
            pageFactory: { StubPage("\($0)") },
            copy: english
        )
        for _ in 0..<RootMenuItem.allCases.firstIndex(of: item)! { _ = page.onInput(.next) }
        return Probe(page: page) { music.calls.value.count }
    }

    private static func playlistsProbe(at index: Int) -> Probe {
        let music = FakeMusic(playlists: makePlaylists("Ride", "Rain", "Home"))
        let page = PlaylistsPageProvider(music: music, copy: english) { StubPage("music") }
        for _ in 0..<index { _ = page.onInput(.next) }
        return Probe(page: page) { music.calls.value.count }
    }

    private let scenarios: [Scenario] = {
        var list: [Scenario] = RootMenuItem.allCases.map { item in
            Scenario(label: "RootMenu at \(item)") { rootProbe(at: item) }
        }
        for playing in [true, false] {
            for title in ["Song", nil] as [String?] {
                for volume in [true, false] {
                    list.append(Scenario(label: "Music playing=\(playing) title=\(title ?? "-") volume=\(volume)") {
                        musicProbe(playing: playing, title: title, volume: volume)
                    })
                }
            }
        }
        for reading in [viGo, nil] as [WeatherPageModel?] {
            for volume in [true, false] {
                list.append(Scenario(label: "Weather reading=\(reading != nil) volume=\(volume)") {
                    weatherProbe(reading: reading, volume: volume)
                })
            }
        }
        list.append(Scenario(label: "Volume") {
            let volume = FakeVolume()
            let music = FakeMusic(volume: volume)
            return Probe(page: VolumePageProvider(volume: volume, music: music, copy: english)) {
                volume.calls.value.count + music.calls.value.count
            }
        })
        for index in 0..<3 {
            list.append(Scenario(label: "Playlists at \(index)") { playlistsProbe(at: index) })
        }
        return list
    }()

    private func hasEffect(_ probe: Probe, _ functionId: FunctionId) -> Bool {
        probe.page.onInput(functionId) != .none || probe.calls() > 0
    }

    private func describe(_ action: MirrorAction) -> String {
        "\(action.token)[functionId=\(action.functionId), slot=\(action.slot)]"
    }

    func testAnEnabledActionAlwaysHasAnEffect() {
        for scenario in scenarios {
            for action in scenario.probe().page.mirror().actions where action.enabled {
                XCTAssertTrue(hasEffect(scenario.probe(), action.functionId), "\(scenario.label): \(describe(action)) is dead")
            }
        }
    }

    func testNoReachableFunctionIsHidden() {
        let pressable = FunctionId.allCases.filter { $0 != .modeSab && $0 != .modeHu }
        for scenario in scenarios {
            let page = scenario.probe().page.mirror()
            for functionId in pressable where hasEffect(scenario.probe(), functionId) {
                let owners = page.actions.filter { $0.functionId == functionId || $0.aliases.contains(functionId) }
                XCTAssertEqual(1, owners.count, "\(scenario.label): \(functionId) is declared by \(owners.map(describe))")
            }
        }
    }

    func testNoCollisions() {
        for scenario in scenarios {
            let page = scenario.probe().page.mirror()
            var claimed: [FunctionId: MirrorAction] = [:]
            for action in page.actions {
                for functionId in [action.functionId] + action.aliases.sorted(by: { $0.rawValue < $1.rawValue }) {
                    if let previous = claimed.updateValue(action, forKey: functionId) {
                        XCTFail("\(scenario.label): \(functionId) is claimed by \(describe(previous)) and \(describe(action))")
                    }
                }
            }
            let slots = page.actions.map(\.slot)
            XCTAssertEqual(slots.count, Set(slots).count, "\(scenario.label): a slot is shared")
        }
    }

    /// Long down is play/pause wherever the rider is.
    func testEveryPageTogglesPlayPauseOnVolumeMute() {
        for scenario in scenarios {
            let probe = scenario.probe()
            let action = probe.page.mirror().actions.first { $0.functionId == .volumeMute }
            XCTAssertTrue(action?.token == .play || action?.token == .pause, scenario.label)
            XCTAssertEqual(.none, probe.page.onInput(.volumeMute), scenario.label)
            XCTAssertEqual(1, probe.calls(), scenario.label)
        }
    }

    func testNeverAContentIconWithTwoLines() {
        for scenario in scenarios {
            let frame = scenario.probe().page.render(requestId: 0)
            if !(frame.contentTextLine1 ?? "").isEmpty, !(frame.contentTextLine2 ?? "").isEmpty {
                XCTAssertEqual(.icNone, frame.contentIconId, scenario.label)
            }
            XCTAssertNoThrow(try frame.encode(), scenario.label)
        }
    }

    func testNoTextDrift() {
        for scenario in scenarios {
            let page = scenario.probe().page
            let mirror = page.mirror()
            let frame = page.render(requestId: 0)
            XCTAssertEqual(frame.headerText, mirror.title, scenario.label)
            XCTAssertEqual(
                [frame.contentTextLine1, frame.contentTextLine2].compactMap { $0 }.filter { !$0.isEmpty },
                mirror.lines,
                scenario.label
            )
            XCTAssertEqual(frame.headerBgColorId, mirror.accent, scenario.label)
        }
    }
}

/// The built-in English fits the dash.
final class ClusterTextTests: XCTestCase {

    func testEveryEnglishLineFitsItsBudget() {
        let english = EnglishClusterText()
        for token in ClusterToken.allCases {
            let text = english.resolve(token)
            XCTAssertFalse(text.isEmpty, "\(token)")
            XCTAssertLessThanOrEqual(text.utf8.count, token.budget.maxBytes, "\(token): \(text)")
        }
    }

    func testTheEnglishWords() {
        let english = EnglishClusterText()
        XCTAssertEqual(
            ["Weather", "Music", "Playlists", "Volume", "No Data", "Playing", "Paused", "of", "Mute"],
            [
                .headerWeather, .headerMusic, .headerPlaylists, .headerVolume, .emptyData, .musicPlaying, .musicPaused,
                .positionOf, .volumeMute,
            ].map(english.resolve)
        )
    }

    /// The longest caption and the widest reading still fit one line of the weather page.
    func testEveryWeatherCaptionFitsALineWithATemperature() {
        for (name, caption) in EnglishClusterText.weatherCaptions {
            let line = "-10°C \(caption)"
            XCTAssertLessThanOrEqual(line.utf8.count, TextBudget.line.maxBytes, "\(name): \(line)")
        }
    }

    func testAnUnknownCaptionNameFallsBackToSomething() {
        XCTAssertFalse(EnglishClusterText.weatherCaption("notAThing").isEmpty)
        XCTAssertEqual("Clear", EnglishClusterText.weatherCaption("clear"))
        XCTAssertEqual("Unknown", EnglishClusterText.weatherCaption("notAThing"))
    }

    func testAClosureResolverIsUsedVerbatim() {
        XCTAssertEqual("headerMusic!", ClusterText { "\($0.rawValue)!" }.resolve(.headerMusic))
    }
}
