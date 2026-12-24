import AVFoundation
import ChibbyCore
import Foundation

/// System-wide media control through the private MediaRemote framework (what Control
/// Center uses). Works on whatever app is playing, if iOS lets a sideloaded app call it.
enum MediaControl {
    enum Command: UInt32 {
        case play = 0, pause = 1, togglePlayPause = 2, next = 4, previous = 5
    }

    private typealias SendCommand = @convention(c) (UInt32, CFDictionary?) -> Bool

    private static let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW)

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let handle, let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: type)
    }

    private static let sendCommand = symbol("MRMediaRemoteSendCommand", as: SendCommand.self)

    @discardableResult
    static func send(_ command: Command) -> String {
        guard let sendCommand else { return "MediaRemote not available" }
        return sendCommand(command.rawValue, nil) ? "\(command) sent" : "\(command) REFUSED by iOS"
    }
}

/// The player the dash's music pages drive: whichever app is playing on the phone, through
/// system media commands. With Spotify connected it also knows the track, the playlist and
/// the rider's playlists; without it, only whether audio is playing.
final class PhoneMusic: MusicControl, @unchecked Sendable {
    let spotify = Spotify()

    private let lock = NSLock()
    private var audible = false
    private var observers: [UUID: AsyncStream<Void>.Continuation] = [:]

    /// Receives the outcome of every media command, for the log.
    var onCommand: (@Sendable (String) -> Void)?

    init() {
        spotify.onChange = { [weak self] in self?.notify() }
        SystemVolume.shared.onChange = { [weak self] in self?.notify() }
    }

    var isPlaying: Bool {
        // The system's answer is immediate; Spotify's can be a few seconds old.
        lock.withLock { audible }
    }

    var title: String? { spotify.playing?.title }

    var artist: String? { spotify.playing?.artist }

    var source: String? {
        guard let playing = spotify.playing else { return nil }
        return spotify.playlists.first { $0.uri == playing.contextUri }?.name ?? "Spotify"
    }

    var playlists: [MusicPlaylist] {
        spotify.playlists.map { MusicPlaylist(id: $0.uri, name: $0.name) }
    }

    var volume: (any MusicVolumeControl)? { SystemVolume.shared }

    func togglePlayPause() {
        // Play and pause are sent by name: players that refuse a toggle still take these.
        let wasPlaying = isPlaying
        send(wasPlaying ? .pause : .play, wasPlaying ? .pause : .play)
        // Show the new state at once; the real one is read back a moment later.
        set(!wasPlaying)
    }

    func next() { send(.next, .next) }

    func previous() { send(.previous, .previous) }

    /// With Spotify playing on this phone the command goes to Spotify itself; otherwise, or
    /// when Spotify does not take it, to whichever app holds the system's media controls.
    private func send(_ spotifyCommand: Spotify.Command, _ systemCommand: MediaControl.Command) {
        let viaSpotify = spotify.playing != nil
        Task { [self] in
            if viaSpotify, await spotify.send(spotifyCommand) {
                onCommand?("\(spotifyCommand) sent to Spotify")
            } else {
                onCommand?(MediaControl.send(systemCommand))
            }
            refreshSoon()
        }
    }

    func play(_ playlist: MusicPlaylist) {
        spotify.play(contextUri: playlist.id)
        refreshSoon()
    }

    func changes() -> AsyncStream<Void> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        lock.withLock { observers[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            self.lock.withLock { self.observers[id] = nil }
        }
        return stream
    }

    /// Reads whether audio is playing and, with Spotify connected, what. No timers of our
    /// own in the background: call it on every wake.
    func refresh() {
        set(AVAudioSession.sharedInstance().isOtherAudioPlaying)
        spotify.poll()
    }

    /// A command takes a moment to reach the player, and the Web API a little longer.
    private func refreshSoon() {
        for delay in [0.8, 3.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                self.set(AVAudioSession.sharedInstance().isOtherAudioPlaying)
                self.spotify.poll(force: true)
            }
        }
    }

    private func set(_ value: Bool) {
        let changed: Bool = lock.withLock {
            guard audible != value else { return false }
            audible = value
            return true
        }
        if changed { notify() }
    }

    private func notify() {
        lock.withLock { Array(observers.values) }.forEach { $0.yield() }
    }
}
