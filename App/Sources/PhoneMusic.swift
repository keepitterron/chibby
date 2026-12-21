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

/// The player the dash's music page drives: whichever app is playing on the phone.
/// iOS only tells us whether audio is playing, so that is all the page shows.
final class PhoneMusic: MusicControl, @unchecked Sendable {
    private let lock = NSLock()
    private var playing = false
    private var observers: [UUID: AsyncStream<Void>.Continuation] = [:]

    /// Receives the outcome of every media command, for the log.
    var onCommand: (@Sendable (String) -> Void)?

    var isPlaying: Bool { lock.withLock { playing } }

    func togglePlayPause() {
        onCommand?(MediaControl.send(.togglePlayPause))
        // Show the new state at once; the real one is read back a moment later.
        set(!isPlaying)
        refreshSoon()
    }

    func next() {
        onCommand?(MediaControl.send(.next))
        refreshSoon()
    }

    func previous() {
        onCommand?(MediaControl.send(.previous))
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

    /// Reads whether another app (Spotify, YouTube, Music…) is playing audio right now.
    /// No timers of our own in the background: call it on every wake.
    func refresh() {
        set(AVAudioSession.sharedInstance().isOtherAudioPlaying)
    }

    private func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.refresh() }
    }

    private func set(_ value: Bool) {
        let listeners: [AsyncStream<Void>.Continuation] = lock.withLock {
            guard playing != value else { return [] }
            playing = value
            return Array(observers.values)
        }
        listeners.forEach { $0.yield() }
    }
}
