// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Reports that the cluster never handed the screen over after a REQUEST_SAB_MODE.
///
/// Sole owner of the "did the BTU grant SAB mode?" question. It observes and reports; the mode
/// itself belongs to ``InputDispatcher`` and is never written here. A grant seen at any point of
/// the wait settles it: a rider who goes back to HU mode afterwards was granted the screen.
///
/// Exists because the Receipt of the 0x0A only acknowledges the command: a session where the BTU
/// acknowledges every frame and the cluster still paints the native tachometer is otherwise
/// indistinguishable, in the logs, from a session that works.
///
/// The wait is measured with the injected clock and fires from a timer or from ``tick()``,
/// whichever comes first after the deadline, so it survives the process being suspended.
public final class SabModeWatchdog: @unchecked Sendable {

    /// How long the rider waits for the handover by default.
    public static let defaultTimeout: Duration = .seconds(10)

    /// One running wait. Cancelling it silences it.
    public final class Wait: @unchecked Sendable {
        fileprivate let mode: @Sendable () -> DashboardMode
        fileprivate let hasGranted: @Sendable () -> Bool
        fileprivate let onNotGranted: @Sendable () -> Void
        fileprivate let deadline: ContinuousClock.Instant
        fileprivate var settled = false
        fileprivate var timer: ClockTimer?
        fileprivate weak var owner: SabModeWatchdog?

        fileprivate init(
            mode: @escaping @Sendable () -> DashboardMode,
            hasGranted: @escaping @Sendable () -> Bool,
            onNotGranted: @escaping @Sendable () -> Void,
            deadline: ContinuousClock.Instant
        ) {
            self.mode = mode
            self.hasGranted = hasGranted
            self.onNotGranted = onNotGranted
            self.deadline = deadline
        }

        /// Whether the wait is still running.
        public var isActive: Bool {
            owner?.lock.synchronized { !settled } ?? false
        }

        public func cancel() {
            owner?.settle(self)
        }
    }

    /// The rider's patience. Read at each ``start(mode:hasGranted:onNotGranted:)``: a change
    /// applies to the next request, never to a wait already running. This class is its only reader.
    private let timeout: @Sendable () async -> Duration
    private let clock: any SessionClock

    fileprivate let lock = NSLock()
    private var waits: [Wait] = []

    public init(timeout: @escaping @Sendable () async -> Duration, clock: any SessionClock = SystemClock()) {
        self.timeout = timeout
        self.clock = clock
    }

    public convenience init(timeout: Duration = SabModeWatchdog.defaultTimeout, clock: any SessionClock = SystemClock()) {
        self.init(timeout: { timeout }, clock: clock)
    }

    /// Starts a wait: `onNotGranted` is called once if, when the timeout runs out, no SAB mode was
    /// seen during the wait and `hasGranted` is false.
    @discardableResult
    public func start(
        mode: @escaping @Sendable () -> DashboardMode,
        hasGranted: @escaping @Sendable () -> Bool = { false },
        onNotGranted: @escaping @Sendable () -> Void
    ) async -> Wait {
        let wait = await timeout()
        let running = Wait(
            mode: mode,
            hasGranted: hasGranted,
            onNotGranted: onNotGranted,
            deadline: clock.now.advanced(by: wait)
        )
        running.owner = self
        lock.synchronized { waits.append(running) }
        let timer = clock.schedule(at: running.deadline) { [weak self] in self?.evaluate(running) }
        let keep: Bool = lock.synchronized {
            guard !running.settled else { return false }
            running.timer = timer
            return true
        }
        if !keep { timer.cancel() }
        evaluate(running)
        return running
    }

    /// Feeds every mode notification: SAB mode settles every running wait.
    public func modeNotified(_ notified: DashboardMode) {
        guard notified == .sabMode else { return }
        for wait in lock.synchronized({ waits }) {
            settle(wait)
        }
    }

    /// Reports every wait whose deadline has passed.
    public func tick() {
        for wait in lock.synchronized({ waits }) {
            evaluate(wait)
        }
    }

    /// Silences every running wait.
    public func cancelAll() {
        for wait in lock.synchronized({ waits }) {
            settle(wait)
        }
    }

    private func evaluate(_ wait: Wait) {
        if wait.mode() == .sabMode {
            settle(wait)
            return
        }
        guard clock.now >= wait.deadline else { return }
        guard settle(wait) else { return }
        if !wait.hasGranted() {
            wait.onNotGranted()
        }
    }

    /// Ends `wait`; `false` when it had already ended.
    @discardableResult
    fileprivate func settle(_ wait: Wait) -> Bool {
        let timer: ClockTimer?? = lock.synchronized {
            guard !wait.settled else { return nil }
            wait.settled = true
            waits.removeAll { $0 === wait }
            defer { wait.timer = nil }
            return .some(wait.timer)
        }
        guard let timer else { return false }
        timer?.cancel()
        return true
    }
}
