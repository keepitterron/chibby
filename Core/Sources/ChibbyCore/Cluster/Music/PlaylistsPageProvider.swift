// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The rider's playlists, one at a time, on a menu screen: the name on the first line and its place
/// in the list on the second.
///
/// `PREVIOUS` moves the cursor up and `NEXT` down, clamped at both ends. `SELECT` plays the playlist
/// under the cursor and hands over to the music page, `BACK` leaves, `MENU` goes back to the
/// carousel and `VOLUME_MUTE` toggles play/pause.
///
/// The list is read on every frame. One that shrinks under the cursor leaves it on the last
/// playlist, and an empty one finishes the page.
public final class PlaylistsPageProvider: PageProvider, @unchecked Sendable {

    public let name = "PlaylistsPage"
    public let onResumeBehavior: ResumeBehavior = .retain

    private let music: any MusicControl
    private let copy: any ClusterTextResolver
    private let musicPage: () -> any PageProvider

    private let lock = NSLock()
    private var cursor: Int

    /// The cursor starts on the playlist named like ``MusicControl/source``, or on the first one.
    ///
    /// - Parameter musicPage: the page a chosen playlist hands over to, asked for on `SELECT` only.
    public init(
        music: any MusicControl,
        copy: any ClusterTextResolver,
        musicPage: @escaping () -> any PageProvider
    ) {
        self.music = music
        self.copy = copy
        self.musicPage = musicPage
        let source = music.source
        cursor = music.playlists.firstIndex { $0.name == source } ?? 0
    }

    public var isFinished: Bool { music.playlists.isEmpty }

    public var selectionIndex: Int { index(in: music.playlists) }

    public func render(requestId: Int) -> PageFrame {
        let list = music.playlists
        return frame(requestId: requestId, list: list, index: index(in: list))
    }

    public func mirror() -> MirrorPage {
        let list = music.playlists
        let index = index(in: list)
        return MirrorPage.of(
            name,
            frame: frame(requestId: mirrorRequestId, list: list, index: index),
            actions: [
                MirrorAction(.carouselPrevious, .previous, .up),
                MirrorAction(.carouselNext, .next, .down),
                MirrorAction(.playPlaylist, .select, .primary),
                MirrorAction(.goBack, .back, .left),
                MirrorAction(music.playPauseToken, .volumeMute, .right),
                MirrorAction(.openRootMenu, .menu, .header),
            ],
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
            let list = music.playlists
            guard !list.isEmpty else { return .pop }
            music.play(list[index(in: list)])
            return .replace(musicPage())
        case .back:
            return .pop
        case .menu:
            return .reset
        case .volumeMute:
            music.togglePlayPause()
            return .none
        case .volumeUp, .volumeDown, .modeSab, .modeHu:
            return .none
        }
    }

    private func frame(requestId: Int, list: [MusicPlaylist], index: Int) -> PageFrame {
        let line1 = list.isEmpty ? "" : list[index].name
        let line2 = list.isEmpty ? "" : "\(index + 1) \(copy.resolve(.positionOf)) \(list.count)"
        let up: IconId = index > 0 ? .menuArrowUp : .icNone
        let down: IconId = index < list.count - 1 ? .menuArrowDown : .icNone
        let right: IconId = list.isEmpty ? .icNone : .menuArrowRight
        return .menu(ProjectionFrame.MenuScreen(
            requestId: requestId,
            headerBgColorId: RootMenuItem.playlists.headerBgColorId,
            headerText: copy.resolve(.headerPlaylists),
            headerTextColorId: .pureWhite,
            bodyBgColorId: RootMenuItem.playlists.bodyBgColorId,
            upActionIconId: up,
            upActionIconTintColorId: up == .icNone ? nil : .pureBlack,
            downActionIconId: down,
            downActionIconTintColorId: down == .icNone ? nil : .pureBlack,
            leftActionIconId: .menuArrowLeft,
            leftActionIconTintColorId: .pureBlack,
            rightActionIconId: right,
            rightActionIconTintColorId: right == .icNone ? nil : .pureBlack,
            contentIconId: .icNone,
            contentIconTintColorId: nil,
            contentTextLine1: line1,
            contentTextColorIdLine1: line1.isEmpty ? nil : .pureWhite,
            contentTextLine2: line2,
            contentTextColorIdLine2: line2.isEmpty ? nil : .greyLight
        ))
    }

    private func index(in list: [MusicPlaylist]) -> Int {
        lock.synchronized { Self.clamp(cursor, in: list) }
    }

    private func moveCursor(_ step: Int) {
        let list = music.playlists
        lock.synchronized { cursor = Self.clamp(Self.clamp(cursor, in: list) + step, in: list) }
    }

    /// `index` held inside `list`; 0 for an empty one.
    private static func clamp(_ index: Int, in list: [MusicPlaylist]) -> Int {
        max(0, min(index, list.count - 1))
    }
}
