// SPDX-License-Identifier: GPL-3.0-or-later

/// The player the music page drives: the phone's media session, whichever app owns it.
///
/// The music page owns the mapping from buttons to these calls, for handlebar presses and mirror
/// taps alike, so the app needs no button handling of its own.
///
/// What changes here (playing, track) reaches the dash through ``changes()``, or, for an
/// implementation that has no stream, through ``DashEngine/invalidate()``.
public protocol MusicControl: AnyObject, Sendable {

    /// Whether audio is playing right now.
    var isPlaying: Bool { get }

    /// The track title, or `nil` when the player does not say.
    var title: String? { get }

    /// The artist, or `nil` when the player does not say.
    var artist: String? { get }

    func togglePlayPause()

    func next()

    func previous()

    /// The phone's output volume, or `nil` when it cannot be controlled. Without it the volume
    /// entry of the carousel is absent and the vertical keys of the music page change tracks.
    var volume: (any MusicVolumeControl)? { get }

    /// A tick for every change of the fields above. The default never ticks.
    func changes() -> AsyncStream<Void>
}

extension MusicControl {
    public var title: String? { nil }
    public var artist: String? { nil }
    public var volume: (any MusicVolumeControl)? { nil }

    public func changes() -> AsyncStream<Void> {
        AsyncStream { $0.finish() }
    }
}

/// The phone volume as the dash shows it.
public struct MusicVolumeLevel: Equatable, Sendable {
    public var percent: Int
    public var isMuted: Bool

    public init(percent: Int = 100, isMuted: Bool = false) {
        self.percent = percent
        self.isMuted = isMuted
    }
}

/// The phone's output volume.
public protocol MusicVolumeControl: AnyObject, Sendable {
    var level: MusicVolumeLevel { get }

    func volumeUp()

    func volumeDown()

    func toggleMute()
}
