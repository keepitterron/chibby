import ChibbyCore
import Foundation

/// The dash as the phone sees it: ChibbyCore's engine, the music and weather it shows, and
/// the mirror state the home screen draws. With no bike connected the engine runs in
/// preview and the mirror is the only screen.
final class DashModel: ObservableObject {
    @Published private(set) var state: MirrorState = .idle

    let music = PhoneMusic()
    let weather = PhoneWeather()
    let engine: DashEngine
    private var updates: Task<Void, Never>?

    init() {
        let engine = DashEngine(musicControl: music, weather: weather)
        self.engine = engine
        state = engine.mirrorState
        let stream = engine.mirrorUpdates()
        updates = Task { @MainActor [weak self] in
            for await state in stream {
                self?.state = state
            }
        }
    }

    deinit { updates?.cancel() }

    /// A tap on one of the mirrored buttons: the same press the handlebar would send.
    func tap(_ action: MirrorAction) {
        guard let projection = state.projection else { return }
        engine.press(action, on: projection)
    }

    /// Catches up with the phone: call on every Bluetooth event and while the app is open.
    func wake(fromBike: Bool) {
        music.refresh()
        if fromBike { weather.refreshIfStale() }
        engine.tick()
    }
}
