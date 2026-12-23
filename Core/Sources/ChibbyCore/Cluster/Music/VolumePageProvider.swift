// SPDX-License-Identifier: GPL-3.0-or-later

/// Live volume page pushed when the rider selects the volume entry of the carousel. The entry only
/// exists when the phone has a ``MusicVolumeControl``.
///
/// `PREVIOUS`/`VOLUME_UP` raise, `NEXT`/`VOLUME_DOWN` lower, `SELECT` toggles mute, `BACK` leaves
/// and `MENU` goes back to the carousel. `VOLUME_MUTE` toggles play/pause of the player, if any.
public final class VolumePageProvider: PageProvider, @unchecked Sendable {

    public let name = "VolumePage"
    public let onResumeBehavior: ResumeBehavior = .retain

    private let volume: any MusicVolumeControl
    private let music: (any MusicControl)?
    private let copy: any ClusterTextResolver

    public init(volume: any MusicVolumeControl, music: (any MusicControl)? = nil, copy: any ClusterTextResolver) {
        self.volume = volume
        self.music = music
        self.copy = copy
    }

    public func render(requestId: Int) -> PageFrame {
        let level = volume.level
        return .live(LiveScreenPresets.volume(
            requestId: requestId,
            header: copy.resolve(.headerVolume),
            mutedText: copy.resolve(.volumeMute),
            percent: level.percent,
            isMuted: level.isMuted
        ))
    }

    /// Each volume zone carries an alias because two functions reach the same call.
    public func mirror() -> MirrorPage {
        var actions = [
            MirrorAction(.volumeUp, .previous, .up, aliases: [.volumeUp]),
            MirrorAction(.volumeDown, .next, .down, aliases: [.volumeDown]),
            MirrorAction(.volumeMute, .select, .primary),
            MirrorAction(.goBack, .back, .left),
        ]
        if let music {
            actions.append(MirrorAction(music.playPauseToken, .volumeMute, .right))
        }
        actions.append(MirrorAction(.openRootMenu, .menu, .header))
        return MirrorPage.of(name, frame: render(requestId: mirrorRequestId), actions: actions)
    }

    public func onInput(_ functionId: FunctionId) -> NavigationAction {
        switch functionId {
        case .back:
            return .pop
        case .menu:
            return .reset
        case .previous, .volumeUp:
            volume.volumeUp()
        case .next, .volumeDown:
            volume.volumeDown()
        case .select:
            volume.toggleMute()
        case .volumeMute:
            music?.togglePlayPause()
        case .modeSab, .modeHu:
            break
        }
        return .none
    }
}
