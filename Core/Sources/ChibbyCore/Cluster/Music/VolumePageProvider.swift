// SPDX-License-Identifier: GPL-3.0-or-later

/// Live volume page pushed when the rider selects the volume entry of the carousel. The entry only
/// exists when the phone has a ``MusicVolumeControl``.
///
/// `PREVIOUS`/`VOLUME_UP` raise, `NEXT`/`VOLUME_DOWN` lower, `SELECT`/`VOLUME_MUTE` toggle mute,
/// `BACK` leaves and `MENU` goes back to the carousel.
public final class VolumePageProvider: PageProvider, @unchecked Sendable {

    public let name = "VolumePage"
    public let onResumeBehavior: ResumeBehavior = .retain

    private let volume: any MusicVolumeControl
    private let copy: any ClusterTextResolver

    public init(volume: any MusicVolumeControl, copy: any ClusterTextResolver) {
        self.volume = volume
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

    /// Each volume zone carries an alias because two functions reach the same call; mute reads
    /// backwards at a glance: `SELECT` is the button the zone sends and `VOLUME_MUTE` the alias.
    public func mirror() -> MirrorPage {
        MirrorPage.of(name, frame: render(requestId: mirrorRequestId), actions: [
            MirrorAction(.volumeUp, .previous, .up, aliases: [.volumeUp]),
            MirrorAction(.volumeDown, .next, .down, aliases: [.volumeDown]),
            MirrorAction(.volumeMute, .select, .primary, aliases: [.volumeMute]),
            MirrorAction(.goBack, .back, .left),
            MirrorAction(.openRootMenu, .menu, .header),
        ])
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
        case .select, .volumeMute:
            volume.toggleMute()
        case .modeSab, .modeHu:
            break
        }
        return .none
    }
}
