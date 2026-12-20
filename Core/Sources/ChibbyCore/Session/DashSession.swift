// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// What the dash told the session, for the app to react to.
public enum DashEvent: Equatable, Sendable {
    /// A handlebar button was pressed (FunctionNotification codes 1...8).
    case buttonPressed(FunctionId)

    /// The cluster switched display mode (codes 9 and 10).
    case modeChanged(DashboardMode)

    /// The cluster still owns the screen when the SAB mode wait ran out: no 0x09 arrived.
    case sabModeNotGranted

    /// Repainting the remembered screen after the grant failed; the next `show` tries again.
    case screenWriteFailed(String)
}

/// Why a ``DashSession`` call did not reach the dash.
public enum DashSessionError: Error, Equatable, Sendable {
    /// ``DashSession/stop()`` was called.
    case stopped

    /// The dash has not granted SAB mode, so it would discard the frame.
    case screenNotGranted
}

/// One connection's worth of dash projection, after assignment: the ControlPoint gateway, the
/// screen projector, the handlebar input, the SAB mode request with its retry and watchdog, and
/// the status bar, wired together.
///
/// Push-style: the caller hands every ControlPoint and FunctionNotification payload to
/// ``receive(controlPointNotification:)`` and ``receive(functionNotification:)`` from its Bluetooth
/// callbacks, in arrival order, and calls ``tick()`` on a regular Bluetooth event (the dash's
/// battery notification every 10 s). Timers also run while the process is awake, but a suspended
/// process runs none, and ``tick()`` catches up on whatever fell due: receipt timeouts, the SAB
/// mode retry and watchdog, and the 5 s status bar keepalive.
///
/// Events come out of ``events()``. One session per connection: after ``stop()`` every write
/// throws ``DashSessionError/stopped`` and the event streams end.
public final class DashSession: @unchecked Sendable {

    /// The status bar is reasserted this often, as a link keepalive.
    public static let keepaliveInterval: Duration = .seconds(5)

    public let requestIds: RequestIdGenerator
    public let gateway: ControlPointGateway
    public let projector: DefaultScreenProjector
    public let input: InputDispatcher
    public let retry: SabModeRetry
    public let watchdog: SabModeWatchdog
    public let indicators: ActiveIndicatorsPublisher

    private enum BaseScreen {
        case live(ProjectionFrame.LiveScreen)
        case menu(ProjectionFrame.MenuScreen)

        func stamped(_ requestId: Int) -> any EncodableProjectionFrame {
            switch self {
            case .live(var frame):
                frame.requestId = requestId
                return frame
            case .menu(var frame):
                frame.requestId = requestId
                return frame
            }
        }
    }

    private let clock: any SessionClock
    private let fallbacks: SabModeFallbacks
    private let broadcaster = EventBroadcaster<DashEvent>(bufferingPolicy: .unbounded)

    private let lock = NSLock()
    private var started = false
    private var stopped = false
    private var desiredBase: BaseScreen?
    private var lastKeepalive: ContinuousClock.Instant?
    private var keepaliveTimer: ClockTimer?

    /// - Parameters:
    ///   - writeControlPoint: writes one frame to the DataCommunication ControlPoint characteristic.
    ///   - clock: the session's time source.
    ///   - fallbacks: what to do when the dash is slow to hand over the screen.
    ///   - sabModeWait: how long to wait for the 0x09 before reporting ``DashEvent/sabModeNotGranted``.
    public init(
        writeControlPoint: @escaping ControlPointGateway.Write,
        clock: any SessionClock = SystemClock(),
        fallbacks: SabModeFallbacks = SabModeFallbacks(),
        sabModeWait: Duration = SabModeWatchdog.defaultTimeout
    ) {
        self.clock = clock
        self.fallbacks = fallbacks
        requestIds = RequestIdGenerator()
        gateway = ControlPointGateway(write: writeControlPoint, clock: clock)
        projector = DefaultScreenProjector(requestIdGenerator: requestIds, gateway: gateway)
        input = InputDispatcher(gateway: gateway)
        retry = SabModeRetry(clock: clock)
        watchdog = SabModeWatchdog(timeout: sabModeWait, clock: clock)
        indicators = ActiveIndicatorsPublisher(screenProjector: projector)
    }

    // MARK: State

    /// The mode the dash last notified.
    public var mode: DashboardMode { input.currentMode }

    /// Whether screens are written, and on whose word.
    public var screenGrant: ScreenGrant { input.screenGrant }

    /// What the dash is believed to show.
    public var renderState: RenderState { projector.renderState }

    /// A new subscription to the session's events, from now on.
    public func events() -> AsyncStream<DashEvent> {
        broadcaster.subscribe()
    }

    // MARK: Lifecycle

    /// Requests SAB mode — the opening REQUEST_SAB_MODE is written before this returns — and
    /// keeps asking until the dash grants it or the opening window closes; starts the SAB mode
    /// watchdog and the status bar keepalive. Call once, after assignment, with the ControlPoint
    /// and FunctionNotification notifications already enabled.
    public func start() async {
        let shouldStart: Bool = lock.synchronized {
            guard !started, !stopped else { return false }
            started = true
            lastKeepalive = clock.now
            return true
        }
        guard shouldStart else { return }
        armKeepalive()

        let input = self.input
        try? await retry.requestUntilGranted(
            mode: { input.currentMode },
            fallbacks: fallbacks,
            request: { [weak self] in await self?.requestSabMode() },
            hasGranted: { input.hasGrantedThisSession },
            assumeGranted: { [weak self] in self?.assumeGranted() }
        )
        guard !isStopped else { return }
        await watchdog.start(
            mode: { input.currentMode },
            hasGranted: { input.hasGrantedThisSession },
            onNotGranted: { [weak self] in self?.broadcaster.emit(.sabModeNotGranted) }
        )
    }

    /// Ends the session: fails the write in flight and every queued one, silences the retry, the
    /// watchdog and the keepalive, forgets the mode, the screen and the status bar, and ends every
    /// event stream.
    public func stop() {
        let timer: ClockTimer? = lock.synchronized {
            stopped = true
            desiredBase = nil
            defer { keepaliveTimer = nil }
            return keepaliveTimer
        }
        timer?.cancel()
        retry.cancel()
        watchdog.cancelAll()
        gateway.stop()
        projector.stop()
        input.reset()
        indicators.forget()
        input.finish()
        broadcaster.finish()
    }

    // MARK: Inbound

    /// A notification of the DataCommunication ControlPoint characteristic: a Receipt.
    public func receive(controlPointNotification payload: Data) {
        gateway.receive(controlPointNotification: payload)
    }

    /// A notification of the FunctionNotification characteristic: a press or a mode change.
    public func receive(functionNotification payload: Data) {
        guard !isStopped, let event = input.receive(functionNotification: payload) else { return }
        switch event {
        case .buttonPressed(let function):
            broadcaster.emit(.buttonPressed(function))
        case .modeChanged(let notified):
            projector.modeChanged(notified)
            retry.modeNotified(notified)
            watchdog.modeNotified(notified)
            broadcaster.emit(.modeChanged(notified))
            if notified == .sabMode {
                // Frames written before the grant was confirmed may have been discarded.
                projector.invalidateShownBase()
                repaint()
            }
        }
    }

    /// Catches up on everything time-based that fell due: receipt timeout, SAB mode retry and
    /// watchdog, status bar keepalive. Call it on every regular Bluetooth event.
    public func tick() {
        guard !isStopped else { return }
        gateway.tick()
        retry.tick()
        watchdog.tick()
        keepaliveIfDue()
    }

    // MARK: Outbound

    /// Shows `screen` as the base screen. Its request id is replaced by the session's own.
    ///
    /// The screen is remembered: while the dash has not granted SAB mode nothing is written, and
    /// the remembered screen is written as soon as the grant arrives. A screen identical to the one
    /// the dash already shows is not written again.
    public func show(_ screen: ProjectionFrame.LiveScreen) async throws {
        try await project(.live(screen))
    }

    /// Shows `menu` as the base screen, like the live screen variant.
    public func show(_ menu: ProjectionFrame.MenuScreen) async throws {
        try await project(.menu(menu))
    }

    /// Puts `popUp` on top of the base screen. Throws ``DashSessionError/screenNotGranted`` while
    /// the dash owns the screen. The popup stays until ``dismissPopUp()``.
    public func showPopUp(_ popUp: QueuedPopUp) async throws {
        guard !isStopped else { throw DashSessionError.stopped }
        guard input.screenGrant != .none else { throw DashSessionError.screenNotGranted }
        _ = try await projector.postPopUp(popUp)
    }

    /// Dismisses the popup on screen, back to the base screen.
    public func dismissPopUp() async throws {
        guard !isStopped else { throw DashSessionError.stopped }
        try await projector.dismissActivePopUp()
    }

    /// Lights exactly `indicators` in the status bar; written only when the mask changed. A failed
    /// write is repaired by the next call or the keepalive.
    public func setIndicators(_ indicators: Set<ActiveIndicator>) async throws {
        guard !isStopped else { throw DashSessionError.stopped }
        await self.indicators.set(indicators)
    }

    /// Turns one status bar indicator on or off, like ``setIndicators(_:)``.
    public func setIndicator(_ indicator: ActiveIndicator, enabled: Bool) async throws {
        guard !isStopped else { throw DashSessionError.stopped }
        await indicators.set(indicator, enabled: enabled)
    }

    // MARK: Internals

    private var isStopped: Bool {
        lock.synchronized { stopped }
    }

    private func project(_ screen: BaseScreen) async throws {
        let granted: Bool = try lock.synchronized {
            guard !stopped else { throw DashSessionError.stopped }
            desiredBase = screen
            return input.screenGrant != .none
        }
        guard granted else { return }
        _ = try await projector.updateBaseScreen(screen.stamped(requestIds.nextId()))
    }

    /// Writes the remembered screen, if any, now that the dash shows ours.
    private func repaint() {
        guard let screen = lock.synchronized({ stopped ? nil : desiredBase }) else { return }
        let frame = screen.stamped(requestIds.nextId())
        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await self.projector.updateBaseScreen(frame)
            } catch {
                if !self.isStopped {
                    self.broadcaster.emit(.screenWriteFailed(String(describing: error)))
                }
            }
        }
    }

    /// Asks the dash for the screen once more (command 0x0A), outside the opening retry: for a
    /// rider who went back to the dash's own screen and wants the phone screen again.
    public func requestSabMode() async {
        // A failed request is not fatal: the retry and the watchdog carry on.
        try? await input.requestSabMode(requestId: requestIds.nextId())
    }

    private func assumeGranted() {
        if input.assumeSabMode() {
            repaint()
        }
    }

    private func armKeepalive() {
        let next: ContinuousClock.Instant? = lock.synchronized {
            guard !stopped, let last = lastKeepalive else { return nil }
            return last.advanced(by: Self.keepaliveInterval)
        }
        guard let next else { return }
        let timer = clock.schedule(at: next) { [weak self] in self?.keepaliveIfDue() }
        let previous: ClockTimer?? = lock.synchronized {
            guard !stopped else { return nil }
            defer { keepaliveTimer = timer }
            return .some(keepaliveTimer)
        }
        guard let previous else {
            timer.cancel()
            return
        }
        previous?.cancel()
    }

    /// Reasserts the status bar when the keepalive interval has elapsed since the last time.
    private func keepaliveIfDue() {
        let now = clock.now
        let due: Bool = lock.synchronized {
            guard !stopped, started, let last = lastKeepalive,
                  now >= last.advanced(by: Self.keepaliveInterval)
            else { return false }
            lastKeepalive = now
            return true
        }
        guard due else { return }
        armKeepalive()
        // Overlapping refreshes queue behind each other in the publisher's write order.
        Task { [weak self] in
            await self?.indicators.refresh()
        }
    }
}
