import AVFoundation
import ChibbyCore
import MediaPlayer
import SwiftUI

/// The phone's output volume, moved through the system volume slider. The slider has to sit
/// in a window to work, so `VolumeHost` keeps a nearly invisible one in the app's root view.
final class SystemVolume: MusicVolumeControl, @unchecked Sendable {
    static let shared = SystemVolume()
    private static let step: Float = 1.0 / 16

    /// Touched on the main queue only.
    let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
    private var beforeMute: Float?

    /// Called after every change, for the dash to repaint.
    var onChange: (@Sendable () -> Void)?

    var level: MusicVolumeLevel {
        let volume = AVAudioSession.sharedInstance().outputVolume
        return MusicVolumeLevel(percent: Int((volume * 100).rounded()), isMuted: volume == 0)
    }

    func volumeUp() { change { $0 + Self.step } }

    func volumeDown() { change { $0 - Self.step } }

    func toggleMute() {
        DispatchQueue.main.async { [self] in
            guard let slider else { return }
            if slider.value > 0 {
                beforeMute = slider.value
                set(0, on: slider)
            } else {
                set(beforeMute ?? 0.5, on: slider)
                beforeMute = nil
            }
        }
    }

    private var slider: UISlider? {
        view.subviews.compactMap { $0 as? UISlider }.first
    }

    private func change(_ next: @escaping (Float) -> Float) {
        DispatchQueue.main.async { [self] in
            guard let slider else { return }
            set(next(slider.value), on: slider)
        }
    }

    private func set(_ value: Float, on slider: UISlider) {
        slider.setValue(min(max(value, 0), 1), animated: false)
        slider.sendActions(for: .valueChanged)
        // The system applies the value a moment later.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.onChange?() }
    }
}

/// Keeps the system volume slider in the window, out of sight.
struct VolumeHost: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView { SystemVolume.shared.view }
    func updateUIView(_ view: MPVolumeView, context: Context) {}
}
