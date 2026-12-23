// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The weather page: the reading the carousel entry summarises, painted in full — temperature and
/// sky on the first line, the place on the second — and the forecast script for whatever tells it.
///
/// `SELECT` asks for a fresh reading (the retry block on the right), `BACK` leaves (the cancel
/// block on the left), `MENU` goes back to the carousel. `VOLUME_MUTE` toggles play/pause of the
/// player, if any, and the vertical keys drive its volume; without a volume control they do nothing.
/// The same zones are offered on standby: asking for a fresh reading is exactly what a page with no
/// reading is for.
public final class WeatherPageProvider: PageProvider, @unchecked Sendable {

    public let name = "WeatherPage"
    public let onResumeBehavior: ResumeBehavior = .retain

    private let source: (any WeatherPageSource)?
    private let music: (any MusicControl)?
    private let copy: any ClusterTextResolver
    private let now: @Sendable () -> Date

    public init(
        source: (any WeatherPageSource)?,
        music: (any MusicControl)? = nil,
        copy: any ClusterTextResolver,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.source = source
        self.music = music
        self.copy = copy
        self.now = now
    }

    public func render(requestId: Int) -> PageFrame {
        let header = copy.resolve(.headerWeather)
        guard let weather = source?.currentWeather else {
            return .live(LiveScreenPresets.weatherStandby(
                requestId: requestId,
                header: header,
                empty: copy.resolve(.emptyData)
            ))
        }
        let temperatureAndCondition = "\(weather.temperatureText) \(weather.caption)"
            .trimmingCharacters(in: .whitespaces)
        return .live(LiveScreenPresets.weather(
            requestId: requestId,
            header: header,
            temperatureAndCondition: temperatureAndCondition,
            location: weather.locationName
        ))
    }

    /// The forecast as of now, built when asked and never at construction.
    public func forecast() -> [WeatherForecastLine] {
        WeatherForecastScript.lines(for: source?.currentWeather, now: now())
    }

    public func mirror() -> MirrorPage {
        var actions = [
            MirrorAction(.refreshWeather, .select, .primary),
            MirrorAction(.goBack, .back, .left),
        ]
        if music?.volume != nil {
            actions += [
                MirrorAction(.volumeUp, .previous, .up, aliases: [.volumeUp]),
                MirrorAction(.volumeDown, .next, .down, aliases: [.volumeDown]),
            ]
        }
        if let music {
            actions.append(MirrorAction(music.playPauseToken, .volumeMute, .right))
        }
        actions.append(MirrorAction(.openRootMenu, .menu, .header))
        return MirrorPage.of(name, frame: render(requestId: mirrorRequestId), actions: actions)
    }

    public func onInput(_ functionId: FunctionId) -> NavigationAction {
        switch functionId {
        case .back:
            return .pop
        case .menu:
            return .reset
        case .select:
            source?.refresh()
        case .previous, .volumeUp:
            music?.volume?.volumeUp()
        case .next, .volumeDown:
            music?.volume?.volumeDown()
        case .volumeMute:
            music?.togglePlayPause()
        case .modeSab, .modeHu:
            break
        }
        return .none
    }
}
