// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Creates the dash pages and decides which instances are kept for the session.
public protocol PageProviderFactory: Sendable {

    /// The root carousel, mounted at the bottom of the stack.
    func createRootMenuPage() -> RootMenuPageProvider

    /// What may claim the screen without the rider asking.
    func createInterruptSource() -> any InterruptSource

    /// The page a carousel entry opens.
    func page(for item: RootMenuItem) -> any PageProvider
}

/// The factory of the Chibby dash: a carousel of weather, music, playlists while the player has
/// some and volume while the phone can control it.
///
/// The music page is kept for the session, because it only reads the player; the other pages
/// are built fresh each time they are opened.
public final class DefaultPageProviderFactory: PageProviderFactory, @unchecked Sendable {

    private let music: (any MusicControl)?
    private let weather: (any WeatherPageSource)?
    private let copy: any ClusterTextResolver
    private let now: @Sendable () -> Date
    private let entries: @Sendable () -> [RootMenuItem]
    private let interrupts: any InterruptSource

    private let lock = NSLock()
    private var musicPage: MusicPageProvider?

    /// - Parameter entries: the carousel in the rider's order; `nil` shows weather, music,
    ///   playlists and volume. Playlists shows only while the player has some, volume only while the
    ///   player has a volume control.
    public init(
        music: (any MusicControl)?,
        weather: (any WeatherPageSource)?,
        copy: any ClusterTextResolver = EnglishClusterText(),
        now: @escaping @Sendable () -> Date = { Date() },
        entries: [RootMenuItem]? = nil,
        interrupts: any InterruptSource = NoInterruptions()
    ) {
        self.music = music
        self.weather = weather
        self.copy = copy
        self.now = now
        let chosen = entries ?? RootMenuItem.allCases
        self.entries = {
            func available(_ item: RootMenuItem) -> Bool {
                switch item {
                case .weather, .music: return true
                case .playlists: return music?.playlists.isEmpty == false
                case .volume: return music?.volume != nil
                }
            }
            let visible = chosen.filter(available)
            return visible.isEmpty ? RootMenuItem.allCases.filter(available) : visible
        }
        self.interrupts = interrupts
    }

    public func createRootMenuPage() -> RootMenuPageProvider {
        RootMenuPageProvider(
            entries: entries,
            music: music,
            weather: weather,
            pageFactory: { item in self.page(for: item) },
            copy: copy
        )
    }

    public func createInterruptSource() -> any InterruptSource {
        interrupts
    }

    public func page(for item: RootMenuItem) -> any PageProvider {
        switch item {
        case .music:
            return musicLivePage() ?? standbyPage(for: item)
        case .weather:
            return WeatherPageProvider(source: weather, music: music, copy: copy, now: now)
        case .playlists:
            guard let music else { return standbyPage(for: item) }
            return PlaylistsPageProvider(music: music, copy: copy, musicPage: { self.page(for: .music) })
        case .volume:
            guard let volume = music?.volume else { return standbyPage(for: item) }
            return VolumePageProvider(volume: volume, music: music, copy: copy)
        }
    }

    /// The live music page, one instance for the session.
    private func musicLivePage() -> MusicPageProvider? {
        guard let music else { return nil }
        return lock.synchronized {
            if let musicPage { return musicPage }
            let page = MusicPageProvider(music: music, copy: copy)
            musicPage = page
            return page
        }
    }

    /// What an entry opens when the phone has nothing behind it: the music page over a silent
    /// player, the weather standby, so the carousel never leads nowhere.
    private func standbyPage(for item: RootMenuItem) -> any PageProvider {
        switch item {
        case .music, .playlists:
            return MusicPageProvider(music: SilentMusicControl(), copy: copy)
        case .weather, .volume:
            return WeatherPageProvider(source: nil, music: music, copy: copy, now: now)
        }
    }
}

/// A player that is never playing and ignores every command.
final class SilentMusicControl: MusicControl, @unchecked Sendable {
    var isPlaying: Bool { false }
    func togglePlayPause() {}
    func next() {}
    func previous() {}
}
