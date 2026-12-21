// SPDX-License-Identifier: GPL-3.0-or-later

/// Live media card pushed when the rider selects the music entry of the carousel.
///
/// The layout puts play/pause on `BACK` (the left block) and the next track on `SELECT` (the right
/// block); `MENU` goes back to the carousel. The vertical keys depend on what the phone can do:
///
/// - with a volume control, `PREVIOUS`/`VOLUME_UP` raise and `NEXT`/`VOLUME_DOWN` lower the volume
///   and `VOLUME_MUTE` toggles mute;
/// - without one, `PREVIOUS` goes to the previous track and `NEXT` to the next one, and the volume
///   keys do nothing.
///
/// With no track title the first line says whether the player is playing or paused.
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
        return .live(LiveScreenPresets.music(
            requestId: requestId,
            header: copy.resolve(.headerMusic),
            title: title.isEmpty ? copy.resolve(playing ? .musicPlaying : .musicPaused) : title,
            artist: music.artist ?? "",
            playing: playing
        ))
    }

    /// Every zone states the effect its press has, not the button that reaches it.
    public func mirror() -> MirrorPage {
        let playPause: MirrorActionToken = music.isPlaying ? .pause : .play
        var actions = [
            MirrorAction(playPause, .back, .primary),
        ]
        if music.volume != nil {
            actions += [
                MirrorAction(.nextTrack, .select, .right),
                MirrorAction(.volumeUp, .previous, .up, aliases: [.volumeUp]),
                MirrorAction(.volumeDown, .next, .down, aliases: [.volumeDown]),
                MirrorAction(.volumeMute, .volumeMute, .left),
            ]
        } else {
            actions += [
                MirrorAction(.nextTrack, .select, .right, aliases: [.next]),
                MirrorAction(.previousTrack, .previous, .left),
            ]
        }
        actions.append(MirrorAction(.openRootMenu, .menu, .header))
        return MirrorPage.of(name, frame: render(requestId: mirrorRequestId), actions: actions)
    }

    public func onInput(_ functionId: FunctionId) -> NavigationAction {
        let volume = music.volume
        switch functionId {
        case .menu:
            return .reset
        case .back:
            music.togglePlayPause()
        case .select:
            music.next()
        case .previous:
            if let volume { volume.volumeUp() } else { music.previous() }
        case .next:
            if let volume { volume.volumeDown() } else { music.next() }
        case .volumeUp:
            volume?.volumeUp()
        case .volumeDown:
            volume?.volumeDown()
        case .volumeMute:
            volume?.toggleMute()
        case .modeSab, .modeHu:
            break
        }
        return .none
    }
}
