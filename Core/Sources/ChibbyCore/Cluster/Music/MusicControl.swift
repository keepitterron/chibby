// SPDX-License-Identifier: GPL-3.0-or-later

/// A playlist the player can start.
public struct MusicPlaylist: Equatable, Hashable, Sendable {
    /// Identifies the playlist to the player, e.g. a context URI. Opaque to the engine.
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// The player the music page drives: the phone's media session, whichever app owns it.
///
/// The pages own the mapping from buttons to these calls, for handlebar presses and mirror
/// taps alike, so the app needs no button handling of its own.
///
/// What changes here (playing, track, source, playlists) reaches the dash through ``changes()``, or, for an
/// implementation that has no stream, through ``DashEngine/invalidate()``.
public protocol MusicControl: AnyObject, Sendable {

    /// Whether audio is playing right now.
    var isPlaying: Bool { get }

    /// The track title, or `nil` when the player does not say.
    var title: String? { get }

    /// The artist, or `nil` when the player does not say.
    var artist: String? { get }

    /// What is playing from, e.g. a playlist name or the player's own, or `nil` when unknown. The
    /// header of the music page.
    var source: String? { get }

    /// The playlists the rider can choose from. While empty, the playlists entry of the carousel is
    /// absent.
    var playlists: [MusicPlaylist] { get }

    func togglePlayPause()

    func next()

    func previous()

    /// Starts `playlist`.
    func play(_ playlist: MusicPlaylist)

    /// The phone's output volume, or `nil` when it cannot be controlled. Without it the volume
    /// entry of the carousel is absent and the vertical keys of the music page do nothing.
    var volume: (any MusicVolumeControl)? { get }

    /// A tick for every change of the fields above. The default never ticks.
    func changes() -> AsyncStream<Void>
}

extension MusicControl {
    public var title: String? { nil }
    public var artist: String? { nil }
    public var source: String? { nil }
    public var playlists: [MusicPlaylist] { [] }
    public var volume: (any MusicVolumeControl)? { nil }

    public func play(_ playlist: MusicPlaylist) {}

    public func changes() -> AsyncStream<Void> {
        AsyncStream { $0.finish() }
    }

    /// What toggling playback does now, for the zone of a mirror page.
    var playPauseToken: MirrorActionToken { isPlaying ? .pause : .play }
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
