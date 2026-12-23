// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

/// A dash as the page engine sees it, recording what it was asked to show.
///
/// Like the session, it keeps a frame shown while the grant is `.none` (``held``) and only counts it
/// as written (``frames``) once granted.
final class FakeClusterScreen: ClusterScreen, @unchecked Sendable {

    private let state = Locked(State())

    private struct State {
        var grant: ScreenGrant = .confirmed
        var indicators: Set<ActiveIndicator> = []
        var frames: [PageFrame] = []
        var held: PageFrame?
        var popUps: [QueuedPopUp] = []
        var dismissCount = 0
        var invalidations = 0
        var failure: Error?
    }

    init(grant: ScreenGrant = .confirmed) {
        state.mutate { $0.grant = grant }
    }

    var screenGrant: ScreenGrant {
        get { state.value.grant }
        set { state.mutate { $0.grant = newValue } }
    }

    var activeIndicators: Set<ActiveIndicator> {
        get { state.value.indicators }
        set { state.mutate { $0.indicators = newValue } }
    }

    var frames: [PageFrame] { state.value.frames }
    var held: PageFrame? { state.value.held }
    var popUps: [QueuedPopUp] { state.value.popUps }
    var dismissCount: Int { state.value.dismissCount }
    var invalidations: Int { state.value.invalidations }

    /// The header of every written frame, in order.
    var headers: [String?] { frames.map(\.headerText) }

    /// The next writes throw `error`, until set back to `nil`.
    func fail(with error: Error?) {
        state.mutate { $0.failure = error }
    }

    /// Runs just before a frame is written.
    let beforeWrite = Locked<(@Sendable () -> Void)?>(nil)

    func show(_ frame: PageFrame) async throws {
        if state.value.grant != .none { beforeWrite.value?() }
        let failure: Error? = state.mutate { state in
            if state.grant == .none {
                state.held = frame
                return nil
            }
            if let failure = state.failure { return failure }
            state.frames.append(frame)
            return nil
        }
        if let failure { throw failure }
    }

    func showPopUp(_ popUp: QueuedPopUp) async throws {
        let granted: Bool = state.mutate { state in
            guard state.grant != .none else { return false }
            state.popUps.append(popUp)
            return true
        }
        if !granted { throw DashSessionError.screenNotGranted }
    }

    func dismissPopUp() async throws {
        state.mutate { $0.dismissCount += 1 }
    }

    func invalidateShownBase() {
        state.mutate { $0.invalidations += 1 }
    }
}

final class FakeVolume: MusicVolumeControl, @unchecked Sendable {
    private let state = Locked(MusicVolumeLevel(percent: 50))
    let calls = Locked<[String]>([])

    var level: MusicVolumeLevel {
        get { state.value }
        set { state.mutate { $0 = newValue } }
    }

    func volumeUp() {
        calls.mutate { $0.append("up") }
        state.mutate { $0.percent = min(100, $0.percent + 10) }
    }

    func volumeDown() {
        calls.mutate { $0.append("down") }
        state.mutate { $0.percent = max(0, $0.percent - 10) }
    }

    func toggleMute() {
        calls.mutate { $0.append("mute") }
        state.mutate { $0.isMuted.toggle() }
    }
}

/// A player that records every command and announces every change.
final class FakeMusic: MusicControl, @unchecked Sendable {
    private struct State {
        var playing = false
        var title: String?
        var artist: String?
        var source: String?
        var playlists: [MusicPlaylist] = []
    }

    private let state = Locked(State())
    let calls = Locked<[String]>([])
    let fakeVolume: FakeVolume?
    private let listeners = Locked<[AsyncStream<Void>.Continuation]>([])

    init(
        playing: Bool = false,
        title: String? = nil,
        artist: String? = nil,
        source: String? = nil,
        playlists: [MusicPlaylist] = [],
        volume: FakeVolume? = nil
    ) {
        fakeVolume = volume
        state.mutate {
            $0.playing = playing
            $0.title = title
            $0.artist = artist
            $0.source = source
            $0.playlists = playlists
        }
    }

    var isPlaying: Bool { state.value.playing }
    var title: String? { state.value.title }
    var artist: String? { state.value.artist }
    var volume: (any MusicVolumeControl)? { fakeVolume }

    var source: String? {
        get { state.value.source }
        set {
            state.mutate { $0.source = newValue }
            announce()
        }
    }

    var playlists: [MusicPlaylist] {
        get { state.value.playlists }
        set {
            state.mutate { $0.playlists = newValue }
            announce()
        }
    }

    func set(playing: Bool? = nil, title: String? = nil, artist: String? = nil) {
        state.mutate {
            if let playing { $0.playing = playing }
            if let title { $0.title = title }
            if let artist { $0.artist = artist }
        }
        announce()
    }

    func togglePlayPause() {
        calls.mutate { $0.append("toggle") }
        state.mutate { $0.playing.toggle() }
        announce()
    }

    func next() { calls.mutate { $0.append("next") } }
    func previous() { calls.mutate { $0.append("previous") } }
    func play(_ playlist: MusicPlaylist) { calls.mutate { $0.append("play \(playlist.id)") } }

    func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
        listeners.mutate { $0.append(continuation) }
        return stream
    }

    private func announce() {
        for listener in listeners.value { listener.yield() }
    }
}

final class FakeWeather: WeatherPageSource, @unchecked Sendable {
    private let reading = Locked<WeatherPageModel?>(nil)
    let refreshes = Locked(0)

    init(_ model: WeatherPageModel? = nil) {
        reading.mutate { $0 = model }
    }

    var currentWeather: WeatherPageModel? {
        get { reading.value }
        set { reading.mutate { $0 = newValue } }
    }

    func refresh() { refreshes.mutate { $0 += 1 } }
}

/// A page that renders a fixed header and answers every press with `action`.
final class StubPage: PageProvider, @unchecked Sendable {
    let name: String
    let onResumeBehavior: ResumeBehavior
    private let action = Locked<NavigationAction>(.none)
    let presses = Locked<[FunctionId]>([])
    let renders = Locked(0)

    init(_ name: String, resume: ResumeBehavior = .retain, action: NavigationAction = .none) {
        self.name = name
        onResumeBehavior = resume
        self.action.mutate { $0 = action }
    }

    func answer(_ next: NavigationAction) {
        action.mutate { $0 = next }
    }

    func render(requestId: Int) -> PageFrame {
        renders.mutate { $0 += 1 }
        return .live(LiveScreenPresets.idle(requestId: requestId).with(header: name))
    }

    func onInput(_ functionId: FunctionId) -> NavigationAction {
        presses.mutate { $0.append(functionId) }
        return action.value
    }

    func mirror() -> MirrorPage {
        MirrorPage.of(name, frame: render(requestId: mirrorRequestId), actions: [
            MirrorAction(.goBack, .back, .left),
            MirrorAction(.open, .select, .right),
        ])
    }
}

private extension ProjectionFrame.LiveScreen {
    func with(header: String) -> ProjectionFrame.LiveScreen {
        var copy = self
        copy.headerText = header
        return copy
    }
}

/// An interrupt source driven by the test.
final class ManualInterrupts: InterruptSource, @unchecked Sendable {
    private let continuations = Locked<[AsyncStream<(any PageProvider)?>.Continuation]>([])

    func interrupting() -> AsyncStream<(any PageProvider)?> {
        let (stream, continuation) = AsyncStream.makeStream(of: (any PageProvider)?.self)
        continuations.mutate { $0.append(continuation) }
        return stream
    }

    func claim(_ page: (any PageProvider)?) {
        for continuation in continuations.value { continuation.yield(page) }
    }

    var subscribers: Int { continuations.value.count }
}

/// Playlists named `names`, with the ids `id0`, `id1`, …
func makePlaylists(_ names: String...) -> [MusicPlaylist] {
    names.enumerated().map { MusicPlaylist(id: "id\($0.offset)", name: $0.element) }
}

let viGo = WeatherPageModel(locationName: "Vigo", temperature: 21, caption: "Partly cloudy", condition: .sunAndCloud)
