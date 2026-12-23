// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// One entry of the root carousel, in canonical order.
///
/// `headerBgColorId` fills the header and `bodyBgColorId` the body. Neither may be `pureWhite` or
/// `pureBlack`: those are the dash's two fixed colours, left out of the palette, and a body painted
/// `pureBlack` is a screen with no colour at all. To add an entry, add a case here, its page in the
/// engine's page factory and its lines in ``RootMenuPageProvider``.
public enum RootMenuItem: String, CaseIterable, Sendable {
    case weather
    case music
    case playlists
    case volume

    public var title: ClusterToken {
        switch self {
        case .weather: return .headerWeather
        case .music: return .headerMusic
        case .playlists: return .headerPlaylists
        case .volume: return .headerVolume
        }
    }

    public var iconId: IconId {
        switch self {
        case .weather: return .weatherSunAndCloud
        case .music, .playlists: return .music
        case .volume: return .volume
        }
    }

    public var headerBgColorId: ColorId {
        switch self {
        case .weather: return .grey
        case .music, .playlists: return .orange
        case .volume: return .grey
        }
    }

    public var bodyBgColorId: ColorId {
        switch self {
        case .weather: return .greyLight
        case .music, .playlists: return .orangeLight
        case .volume: return .greyLight
        }
    }
}

/// Where the rider is on the carousel. `item` is `nil` until the first move, which means "the first
/// entry, whichever it is now"; after that the focus follows the entry, and `index` is where it was
/// the last time it moved, so an entry that vanishes hands over to its neighbour.
struct RootMenuFocus: Equatable {
    var item: RootMenuItem?
    var index: Int

    func index(in list: [RootMenuItem]) -> Int {
        if let item, let at = list.firstIndex(of: item) { return at }
        return min(max(index, 0), list.count - 1)
    }
}

/// Root page: a vertical carousel of features rendered as a menu screen.
///
/// `PREVIOUS` moves the cursor up, `NEXT` down, `SELECT` opens the entry, `MENU` returns to the root
/// and `VOLUME_MUTE` toggles play/pause of the player, if any. The cursor clamps instead of wrapping, and the arrows say so: up on all but the first
/// entry, down on all but the last, right while the entry can be opened.
///
/// The entries are read on every frame, because the layout can change while the carousel is on the
/// dash. The page factory is called from exactly one place, the `SELECT` branch, and only once the
/// entry can be opened: nothing on the projection path builds a page.
public final class RootMenuPageProvider: PageProvider, @unchecked Sendable {

    public let name = "RootMenu"
    public let onResumeBehavior: ResumeBehavior = .retain

    private let entries: @Sendable () -> [RootMenuItem]
    private let music: (any MusicControl)?
    private let weather: (any WeatherPageSource)?
    private let pageFactory: (RootMenuItem) -> any PageProvider
    private let copy: any ClusterTextResolver
    private let musicLoadingPageFactory: (() -> any PageProvider)?

    private let lock = NSLock()
    private var focus = RootMenuFocus(item: nil, index: 0)

    /// - Parameters:
    ///   - entries: the visible entries in the rider's order; an empty list shows every entry.
    ///   - pageFactory: the page an entry opens. Total: every entry opens something.
    ///   - musicLoadingPageFactory: when given, a player that is not playing opens this page first
    ///     (see ``musicEntryPage(isPlaying:livePage:loadingPage:)``).
    public init(
        entries: @escaping @Sendable () -> [RootMenuItem] = { RootMenuItem.allCases },
        music: (any MusicControl)?,
        weather: (any WeatherPageSource)?,
        pageFactory: @escaping (RootMenuItem) -> any PageProvider,
        copy: any ClusterTextResolver,
        musicLoadingPageFactory: (() -> any PageProvider)? = nil
    ) {
        self.entries = entries
        self.music = music
        self.weather = weather
        self.pageFactory = pageFactory
        self.copy = copy
        self.musicLoadingPageFactory = musicLoadingPageFactory
    }

    /// The carousel as it stands right now.
    public var items: [RootMenuItem] {
        let list = entries()
        return list.isEmpty ? RootMenuItem.allCases : list
    }

    public var selectionIndex: Int {
        let list = items
        return lock.synchronized { focus.index(in: list) }
    }

    public var selectedItem: RootMenuItem {
        let list = items
        return list[lock.synchronized { focus.index(in: list) }]
    }

    /// The arrow, the press and the mirror's open zone all read this one property, so they cannot
    /// disagree. Playlists open while the player has some; every other entry can always be
    /// opened: the weather page is where a missing reading is asked for.
    private func canEnter(_ item: RootMenuItem) -> Bool {
        switch item {
        case .weather, .music, .volume: return true
        case .playlists: return music?.playlists.isEmpty == false
        }
    }

    public func render(requestId: Int) -> PageFrame {
        let list = items
        let index = lock.synchronized { focus.index(in: list) }
        let item = list[index]

        var preferredIcon = item.iconId
        var line1 = ""
        var line2 = ""
        switch item {
        case .weather:
            // NO_WEATHER, not the feature icon, while there is no reading.
            let reading = weather?.currentWeather
            preferredIcon = reading?.condition.iconId ?? .noWeather
            line1 = reading?.temperatureText ?? ""
        case .music:
            let playing = music?.isPlaying ?? false
            let title = music?.title ?? ""
            if playing {
                preferredIcon = title.isEmpty ? .activeMusic : .icNone
                line1 = title
                line2 = music?.artist ?? ""
            }
        case .playlists, .volume:
            break
        }

        // An entry sends either a content icon or a second line, never both: the cluster rejects
        // the pair at the contentIconId byte.
        let contentIcon: IconId = line2.isEmpty ? preferredIcon : .icNone

        // A tint byte reaches the wire only with its icon, so the pairs stay consistent or every
        // later field shifts.
        let up: IconId = index > 0 ? .menuArrowUp : .icNone
        let down: IconId = index < list.count - 1 ? .menuArrowDown : .icNone
        let right: IconId = canEnter(item) ? .menuArrowRight : .icNone

        return .menu(ProjectionFrame.MenuScreen(
            requestId: requestId,
            headerBgColorId: item.headerBgColorId,
            headerText: copy.resolve(item.title),
            headerTextColorId: .pureWhite,
            bodyBgColorId: item.bodyBgColorId,
            upActionIconId: up,
            upActionIconTintColorId: up == .icNone ? nil : Self.arrowTint,
            downActionIconId: down,
            downActionIconTintColorId: down == .icNone ? nil : Self.arrowTint,
            leftActionIconId: .icNone,
            leftActionIconTintColorId: nil,
            rightActionIconId: right,
            rightActionIconTintColorId: right == .icNone ? nil : Self.arrowTint,
            contentIconId: contentIcon,
            contentIconTintColorId: contentIcon == .icNone ? nil : Self.contentIconTint,
            contentTextLine1: line1,
            contentTextColorIdLine1: line1.isEmpty ? nil : .pureWhite,
            contentTextLine2: line2,
            contentTextColorIdLine2: line2.isEmpty ? nil : .greyLight
        ))
    }

    /// One zone per branch of ``onInput(_:)``, play/pause only with a player. There is no volume zone:
    /// `VOLUME_UP` and `VOLUME_DOWN` do nothing here. `open` is the one zone that can be handed
    /// over disabled.
    public func mirror() -> MirrorPage {
        let list = items
        let index = lock.synchronized { focus.index(in: list) }
        var actions = [
            MirrorAction(.carouselPrevious, .previous, .up),
            MirrorAction(.carouselNext, .next, .down),
            MirrorAction(.open, .select, .primary, enabled: canEnter(list[index])),
        ]
        if let music {
            actions.append(MirrorAction(music.playPauseToken, .volumeMute, .right))
        }
        actions.append(MirrorAction(.openRootMenu, .menu, .header))
        return MirrorPage.of(
            name,
            frame: render(requestId: mirrorRequestId),
            actions: actions,
            menuPosition: MirrorMenuPosition(index: index, count: list.count)
        )
    }

    public func onInput(_ functionId: FunctionId) -> NavigationAction {
        switch functionId {
        case .previous:
            moveCursor(-1)
            return .invalidate
        case .next:
            moveCursor(+1)
            return .invalidate
        case .select:
            let item = selectedItem
            guard canEnter(item) else { return .none }
            if item == .music, let loading = musicLoadingPageFactory {
                return .next(musicEntryPage(
                    isPlaying: music?.isPlaying ?? false,
                    livePage: { pageFactory(.music) },
                    loadingPage: loading
                ))
            }
            return .next(pageFactory(item))
        case .menu:
            return .reset
        case .volumeMute:
            music?.togglePlayPause()
            return .none
        default:
            return .none
        }
    }

    private func moveCursor(_ step: Int) {
        let list = items
        lock.synchronized {
            let before = focus.index(in: list)
            let after = min(max(before + step, 0), list.count - 1)
            // Written at the edge too: that anchors a focus still on "the first entry" to the entry
            // itself.
            focus = RootMenuFocus(item: list[after], index: after)
        }
    }

    private static let arrowTint: ColorId = .pureBlack
    private static let contentIconTint: ColorId = .pureWhite
}
