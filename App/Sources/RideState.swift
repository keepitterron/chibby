import AVFoundation
import ChibbyCore
import Foundation

/// What the dash shows: only whether audio is playing. No GPS, no timers of our own;
/// it is refreshed on Bluetooth events, which is all iOS wakes us for in the background.
final class RideState: ObservableObject {
    @Published private(set) var isAudioPlaying = false

    /// Public API: true while another app (Spotify, YouTube, Music…) is playing audio.
    func refresh() {
        let playing = AVAudioSession.sharedInstance().isOtherAudioPlaying
        if playing != isAudioPlaying { isAudioPlaying = playing }
    }

    /// The music screen: play/pause on the left action, next on the right.
    func musicScreen(requestId: Int) -> ProjectionFrame.LiveScreen {
        LiveScreenPresets.music(requestId: requestId,
                                header: "Music",
                                title: isAudioPlaying ? "Playing" : "Paused",
                                artist: "",
                                playing: isAudioPlaying)
    }
}
