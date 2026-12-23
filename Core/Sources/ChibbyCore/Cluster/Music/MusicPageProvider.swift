// SPDX-License-Identifier: GPL-3.0-or-later

/// Live media card pushed when the rider selects the music entry of the carousel, or plays a
/// playlist.
///
/// The horizontal keys change tracks: `BACK` (the left block) goes to the previous one and `SELECT`
/// (the right block) to the next one. `VOLUME_MUTE` toggles play/pause and `MENU` goes back to the
/// carousel. With a volume control `PREVIOUS`/`VOLUME_UP` raise and `NEXT`/`VOLUME_DOWN` lower the
/// volume; without one they do nothing.
///
/// The header names what is playing from. The lines are the track and its artist, whose place the
/// paused word takes while the player is paused; with no track title a single line says whether it
/// is playing or paused.
public final class MusicPageProvider: PageProvider, @unchecked Sendable {

    public let name = "MusicPage"
    public let onResumeBehavior: ResumeBehavior = .retain

    private let music: any MusicControl
    private let copy: any ClusterTextResolver

    public init(music: any MusicControl, copy: any ClusterTextResolver) {
        self.music = music
        self.copy = copy
    }

    public func render(requestId: Int) -> PageFrame {
        let playing = music.isPlaying
        let title = music.title ?? ""
        let line1: String
        let line2: String
        if title.isEmpty {
            line1 = copy.resolve(playing ? .musicPlaying : .musicPaused)
            line2 = ""
        } else {
            line1 = title
            line2 = playing ? music.artist ?? "" : copy.resolve(.musicPaused)
        }
        return .live(LiveScreenPresets.music(
            requestId: requestId,
            header: DataHeader.text(music.source) ?? copy.resolve(.headerMusic),
            title: line1,
            artist: line2
        ))
    }

    /// Every zone states the effect its press has, not the button that reaches it.
    public func mirror() -> MirrorPage {
        var actions = [
            MirrorAction(music.playPauseToken, .volumeMute, .primary),
            MirrorAction(.previousTrack, .back, .left),
            MirrorAction(.nextTrack, .select, .right),
        ]
        if music.volume != nil {
            actions += [
                MirrorAction(.volumeUp, .previous, .up, aliases: [.volumeUp]),
                MirrorAction(.volumeDown, .next, .down, aliases: [.volumeDown]),
            ]
        }
        actions.append(MirrorAction(.openRootMenu, .menu, .header))
        return MirrorPage.of(name, frame: render(requestId: mirrorRequestId), actions: actions)
    }

    public func onInput(_ functionId: FunctionId) -> NavigationAction {
        switch functionId {
        case .menu:
            return .reset
        case .back:
            music.previous()
        case .select:
            music.next()
        case .volumeMute:
            music.togglePlayPause()
        case .previous, .volumeUp:
            music.volume?.volumeUp()
        case .next, .volumeDown:
            music.volume?.volumeDown()
        case .modeSab, .modeHu:
            break
        }
        return .none
    }
}
