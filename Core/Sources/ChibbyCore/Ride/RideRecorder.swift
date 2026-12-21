// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// **Owner of the recording in progress**: the receiver request, the filter, the motion state, the
/// batch not yet handed over and ``live``. At most one recording at a time.
///
/// It never writes a file: batches go to the sink every ``batchInterval`` or ``batchFixes`` fixes,
/// and ``stop(reason:)`` hands over what is pending and the close before it returns. The store closes
/// the segment on its own queue.
///
/// Every method may be called from any thread.
public final class RideRecorder: @unchecked Sendable {

    public static let batchInterval: Duration = .seconds(10)
    public static let batchFixes = 20

    /// Everything about one recording. Read and written with the recorder's lock held.
    private final class Segment: @unchecked Sendable {
        let id: String
        let startMillis: Int64
        var fixes: [Fix] = []
        var events: [RideEvent] = []
        var filter = FixFilter()
        var detector = MotionDetector()
        var lastFix: Fix?
        var distanceMeters = 0.0
        var pressureHpa: Double?

        /// `nil` until the first evaluation.
        var locationAvailable: Bool?

        /// What the receiver was last asked for; `nil` while no fix is wanted.
        var request: GnssRequest?
        var followers: [Task<Void, Never>] = []
        var flushTimer: ClockTimer?

        init(id: String, startMillis: Int64) {
            self.id = id
            self.startMillis = startMillis
        }
    }

    private let sink: any RideCommandSink
    private let positions: any RidePositionSource
    private let pressure: (any PressureSource)?
    private let conditions: RideDeviceConditions
    private let signals: RideSignals
    private let settings: ObservableValue<RideSettings>
    private let clock: any SessionClock
    private let now: @Sendable () -> Int64
    private let newId: @Sendable () -> String

    private let lock = NSLock()
    private var current: Segment?
    private var pressureTask: Task<Void, Never>?
    private let liveRide = ObservableValue<LiveRide?>(nil)

    /// - Parameters:
    ///   - sink: where the recording goes, normally the ``FileRideStore``.
    ///   - pressure: `nil` on a phone without a barometer.
    ///   - clock: the monotonic clock, for the batch interval.
    ///   - now: the wall clock in epoch milliseconds, for the segment's ends and its events.
    ///   - newId: names each segment; it becomes a directory name.
    public init(
        sink: any RideCommandSink,
        positions: any RidePositionSource,
        pressure: (any PressureSource)? = nil,
        conditions: RideDeviceConditions,
        signals: RideSignals = RideSignals(),
        settings: ObservableValue<RideSettings>,
        clock: any SessionClock = SystemClock(),
        now: @escaping @Sendable () -> Int64 = { WeatherInfo.currentMillis() },
        newId: @escaping @Sendable () -> String = { UUID().uuidString }
    ) {
        self.sink = sink
        self.positions = positions
        self.pressure = pressure
        self.conditions = conditions
        self.signals = signals
        self.settings = settings
        self.clock = clock
        self.now = now
        self.newId = newId
    }

    deinit {
        close(.sessionClosed, reason: nil)
    }

    // MARK: Live ride

    /// The ride being recorded, or `nil` when nothing is.
    public var live: LiveRide? { liveRide.value }

    /// The live ride now, then its changes.
    public func liveUpdates() -> AsyncStream<LiveRide?> { liveRide.updates() }

    // MARK: Session

    /// Records a segment for `session` until ``stop(reason:)``, a critical battery, or the ride log
    /// being turned off. A recording in progress is closed first. With the ride log off it does
    /// nothing.
    public func start(_ session: RideSessionInfo) {
        lock.synchronized {
            close(.sessionClosed, reason: "REPLACED")
            let initial = settings.value
            guard initial.enabled else { return }
            let segment = Segment(id: newId(), startMillis: now())
            current = segment
            sink.submit(.open(RideCommand.Open(
                segmentId: segment.id,
                sessionId: session.sessionId,
                vehicleId: session.vehicleId,
                vehicleName: session.vehicleName,
                startMillis: segment.startMillis,
                mergeWindowMillis: initial.mergeWindowMillis
            )))
            follow(segment)
            armFlush(segment)
            evaluate(segment)
        }
    }

    /// Hands over what is pending and the close. Does nothing when no ride is being recorded.
    public func stop(reason: String?) {
        lock.synchronized { close(.sessionClosed, reason: reason) }
    }

    // MARK: Inputs

    private func follow(_ segment: Segment) {
        let fixes = positions.fixes()
        let battery = conditions.battery.updates()
        let location = conditions.locationAvailable.updates()
        let settings = settings.updates()
        let signals = signals
        segment.followers = [
            Task { [weak self] in
                for await fix in fixes { self?.whileRecording(segment) { $0.receive(fix, in: segment) } }
            },
            Task { [weak self] in
                for await _ in battery { self?.whileRecording(segment) { $0.evaluate(segment) } }
            },
            Task { [weak self] in
                for await _ in location { self?.whileRecording(segment) { $0.evaluate(segment) } }
            },
            Task { [weak self] in
                for await _ in settings { self?.whileRecording(segment) { $0.evaluate(segment) } }
            },
            Task { [weak self] in
                for await kind in await signals.markers() {
                    self?.whileRecording(segment) { $0.mark(kind, in: segment) }
                }
            },
            Task { [weak self] in
                var previous: WeatherReading?
                for await info in await signals.weather() {
                    guard let info else { continue }
                    let reading = WeatherReading(info)
                    // The place name flips between neighbouring towns on the same reading: only the
                    // weather counts.
                    if let previous, previous.celsius == reading.celsius,
                       previous.condition == reading.condition { continue }
                    previous = reading
                    self?.whileRecording(segment) { $0.note(reading, in: segment) }
                }
            },
        ]
    }

    /// Runs `body` locked if `segment` is still the one being recorded.
    private func whileRecording(_ segment: Segment, _ body: (RideRecorder) -> Void) {
        lock.synchronized {
            if current === segment { body(self) }
        }
    }

    // Everything below runs with the lock held.

    /// Brings the recording in line with the settings, the location, the battery and the motion.
    /// Turning location on mid-ride starts the fixes without anything else moving.
    private func evaluate(_ segment: Segment) {
        let settings = settings.value
        guard settings.enabled else {
            close(.sessionClosed, reason: "RIDE_LOG_OFF")
            return
        }
        let available = conditions.locationAvailable.value
        if available != segment.locationAvailable {
            segment.locationAvailable = available
            if available {
                startPressure(segment)
            } else {
                mark(.gnssDisabled, in: segment)
                stopReceiving(segment)
            }
        }
        publish(segment)
        guard available else { return }

        let battery = conditions.battery.value
        let decision = SamplingPolicy.decide(SamplingInput(
            mode: settings.gnssMode,
            charging: battery.charging,
            batteryPercent: battery.percent,
            motion: segment.detector.state,
            stoppedForMillis: segment.lastFix.map { segment.detector.stoppedForMillis(now: $0.timeMillis) } ?? 0
        ))
        switch decision {
        case .closeLowBattery:
            mark(.lowBattery, in: segment)
            close(.lowBattery, reason: nil)
        case .request(let request):
            guard request != segment.request else { return }
            segment.request = request
            segment.events.append(.samplingChanged(RideEvent.SamplingChanged(
                timeMillis: now(),
                latitude: segment.lastFix?.latitude,
                longitude: segment.lastFix?.longitude,
                request: request
            )))
            positions.request(request)
        }
    }

    private func receive(_ raw: Fix, in segment: Segment) {
        guard segment.request != nil, raw.latitude.isFinite, raw.longitude.isFinite else { return }
        var fix = raw
        fix.pressureHpa = raw.pressureHpa ?? segment.pressureHpa
        guard segment.filter.accept(fix) == .accepted else { return }
        segment.detector.update(fix)
        if let last = segment.lastFix { segment.distanceMeters += Distance.legMeters(last, fix) }
        segment.lastFix = fix
        segment.fixes.append(fix)
        if segment.fixes.count >= Self.batchFixes { flush(segment) }
        evaluate(segment)
    }

    private func mark(_ kind: MarkerKind, in segment: Segment) {
        segment.events.append(.marker(RideEvent.Marker(
            timeMillis: now(),
            latitude: segment.lastFix?.latitude,
            longitude: segment.lastFix?.longitude,
            kind: kind
        )))
    }

    private func note(_ reading: WeatherReading, in segment: Segment) {
        segment.events.append(.weather(RideEvent.Weather(
            timeMillis: now(),
            latitude: segment.lastFix?.latitude,
            longitude: segment.lastFix?.longitude,
            celsius: reading.celsius,
            condition: reading.condition,
            caption: reading.caption,
            place: reading.place
        )))
    }

    /// The barometer only runs while fixes can be asked for: a session that cannot record pays
    /// nothing. A subscription begins once the one before it has ended.
    private func startPressure(_ segment: Segment) {
        guard let pressure else { return }
        let previous = pressureTask
        previous?.cancel()
        pressureTask = Task { [weak self] in
            await previous?.value
            guard !Task.isCancelled else { return }
            for await hpa in pressure.readings() {
                self?.whileRecording(segment) { _ in segment.pressureHpa = hpa }
            }
        }
    }

    private func stopReceiving(_ segment: Segment) {
        pressureTask?.cancel()
        guard segment.request != nil else { return }
        segment.request = nil
        positions.request(nil)
    }

    private func armFlush(_ segment: Segment) {
        segment.flushTimer = clock.schedule(at: clock.now.advanced(by: Self.batchInterval)) { [weak self] in
            self?.whileRecording(segment) {
                $0.flush(segment)
                $0.armFlush(segment)
            }
        }
    }

    private func flush(_ segment: Segment) {
        if segment.fixes.isEmpty && segment.events.isEmpty { return }
        sink.submit(.append(segmentId: segment.id, fixes: segment.fixes, events: segment.events))
        segment.fixes = []
        segment.events = []
    }

    private func close(_ kind: CloseKind, reason: String?) {
        guard let segment = current else { return }
        current = nil
        segment.flushTimer?.cancel()
        segment.followers.forEach { $0.cancel() }
        segment.followers = []
        stopReceiving(segment)
        flush(segment)
        sink.submit(.close(segmentId: segment.id, kind: kind, reason: reason, endMillis: now()))
        liveRide.value = nil
    }

    private func publish(_ segment: Segment) {
        let status: LiveRideStatus
        if segment.locationAvailable != true {
            status = .locationUnavailable
        } else {
            status = segment.lastFix == nil ? .waitingForFix : .recording
        }
        liveRide.value = LiveRide(
            segmentId: segment.id,
            startMillis: segment.startMillis,
            distanceMeters: segment.distanceMeters,
            status: status
        )
    }
}

/// The part of a weather reading a ride keeps, in Celsius.
private struct WeatherReading {
    let celsius: Double
    let condition: WeatherConditionType
    let caption: WmoCaption
    let place: String?

    init(_ info: WeatherInfo) {
        if info.temperatureUnit.contains("F") {
            celsius = Double(RideRounding.int64(Double(info.temperature - 32) * 5 / 9 * 10)) / 10
        } else {
            celsius = Double(info.temperature)
        }
        condition = info.type
        caption = info.caption
        place = info.locationName.isBlank ? nil : info.locationName
    }
}
