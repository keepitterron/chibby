// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Two fallbacks for a cluster that is slow to hand over, both off unless the rider turns them on.
/// Read once per session, at open.
public struct SabModeFallbacks: Equatable, Sendable {
    /// Every HU mode notification before the first grant writes REQUEST_SAB_MODE again.
    public var rerequestOnHuMode: Bool

    /// After the timeout the engine projects as if the grant had arrived.
    public var projectWithoutGrant: Bool

    public init(rerequestOnHuMode: Bool = false, projectWithoutGrant: Bool = false) {
        self.rerequestOnHuMode = rerequestOnHuMode
        self.projectWithoutGrant = projectWithoutGrant
    }
}

/// Asks for SAB mode until the cluster grants it or the opening window closes.
///
/// Sole owner of every REQUEST_SAB_MODE written before the first grant of a session: the opening
/// one, the one at the timeout, and, with ``SabModeFallbacks/rerequestOnHuMode``, one per HU mode
/// notification in between. After the first grant, or once the window has closed, it writes
/// nothing: returning to HU mode is the rider's call and is never re-requested.
///
/// The window is a 5 s timeout that writes REQUEST_SAB_MODE again and then stops listening. The
/// spacing bounds the re-requests: without a rate limit, a BTU that answered each request with a
/// HU mode would be asked once per round trip. The first HU mode is answered at once, the next ones
/// no closer than the spacing.
///
/// One decision is taken at a time and never while a request is being written, so a request is
/// never interrupted half-written and never overlaps another. A grant beats the timeout, and the
/// timeout beats a pending HU mode. Every decision compares timestamps of the injected clock: it
/// runs from timers, from ``modeNotified(_:)`` and from ``tick()``, so a window that fell due while
/// the process was suspended closes on the next event.
public final class SabModeRetry: @unchecked Sendable {

    public static let defaultTimeout: Duration = .seconds(5)
    public static let defaultSpacing: Duration = .seconds(1)

    private final class Window {
        let fallbacks: SabModeFallbacks
        let mode: @Sendable () -> DashboardMode
        let request: @Sendable () async throws -> Void
        let hasGranted: @Sendable () -> Bool
        let assumeGranted: @Sendable () -> Void

        var granted: Bool
        var huModeSeen = false
        var deadline: ContinuousClock.Instant?
        var spacedUntil: ContinuousClock.Instant?
        var requesting = false
        var closed = false
        var timers: [ClockTimer] = []

        init(
            fallbacks: SabModeFallbacks,
            mode: @escaping @Sendable () -> DashboardMode,
            request: @escaping @Sendable () async throws -> Void,
            hasGranted: @escaping @Sendable () -> Bool,
            assumeGranted: @escaping @Sendable () -> Void,
            granted: Bool
        ) {
            self.fallbacks = fallbacks
            self.mode = mode
            self.request = request
            self.hasGranted = hasGranted
            self.assumeGranted = assumeGranted
            self.granted = granted
        }
    }

    private enum Decision {
        case none
        case timedOut
        case rerequest
    }

    private let timeout: Duration
    private let spacing: Duration
    private let clock: any SessionClock

    private let lock = NSLock()
    private var window: Window?

    public init(
        timeout: Duration = SabModeRetry.defaultTimeout,
        spacing: Duration = SabModeRetry.defaultSpacing,
        clock: any SessionClock = SystemClock()
    ) {
        self.timeout = timeout
        self.spacing = spacing
        self.clock = clock
    }

    /// Writes the opening request before returning, and leaves the rest of the window running.
    /// A window already open is closed first. A failure of the opening request is rethrown and no
    /// window is left open; failures of the later requests are ignored.
    ///
    /// - Parameters:
    ///   - mode: the cluster's mode as state; SAB mode in it closes the window.
    ///   - request: writes one REQUEST_SAB_MODE.
    ///   - hasGranted: whether the cluster granted SAB mode at any point of the session.
    ///   - assumeGranted: called once, after the request at the timeout, and only with
    ///     ``SabModeFallbacks/projectWithoutGrant``.
    public func requestUntilGranted(
        mode: @escaping @Sendable () -> DashboardMode,
        fallbacks: SabModeFallbacks,
        request: @escaping @Sendable () async throws -> Void,
        hasGranted: @escaping @Sendable () -> Bool = { false },
        assumeGranted: @escaping @Sendable () -> Void
    ) async throws {
        cancel()
        let opened = Window(
            fallbacks: fallbacks,
            mode: mode,
            request: request,
            hasGranted: hasGranted,
            assumeGranted: assumeGranted,
            granted: hasGranted() || mode() == .sabMode
        )
        // Listening starts before the opening request: on the bike the HU mode lands 3 to 37 ms
        // after the 0x0A is written, while the request still waits for its Receipt.
        lock.synchronized { window = opened }

        do {
            try await request()
        } catch {
            close(opened)
            throw error
        }

        let deadline = clock.now.advanced(by: timeout)
        let armed: Bool = lock.synchronized {
            guard !opened.closed else { return false }
            opened.deadline = deadline
            return true
        }
        guard armed else { return }
        arm(opened, at: deadline)
        evaluate(opened)
    }

    /// Feeds every mode notification as it arrives, repeats included: a HU mode delivered on top
    /// of HU mode is exactly the one that matters here.
    public func modeNotified(_ notified: DashboardMode) {
        guard let current = lock.synchronized({ window }) else { return }
        lock.synchronized {
            guard !current.closed else { return }
            switch notified {
            case .sabMode:
                current.granted = true
            case .huMode:
                if current.fallbacks.rerequestOnHuMode && !current.granted {
                    current.huModeSeen = true
                }
            }
        }
        evaluate(current)
    }

    /// Takes whatever decision fell due, measured against the clock.
    public func tick() {
        guard let current = lock.synchronized({ window }) else { return }
        evaluate(current)
    }

    /// Closes the window without writing anything more.
    public func cancel() {
        guard let current = lock.synchronized({ window }) else { return }
        close(current)
    }

    /// Whether the opening window is still open.
    public var isWindowOpen: Bool {
        lock.synchronized { window.map { !$0.closed } ?? false }
    }

    private func evaluate(_ current: Window) {
        // Read outside the lock: they call into the owner of the mode.
        let modeIsSab = current.mode() == .sabMode
        let now = clock.now

        var finished: [ClockTimer] = []
        let decision: Decision = lock.synchronized {
            guard !current.closed, let deadline = current.deadline, !current.requesting else { return .none }
            if current.granted || modeIsSab {
                current.granted = true
                finished = closeLocked(current)
                return .none
            }
            if now >= deadline {
                finished = closeLocked(current)
                return .timedOut
            }
            if current.huModeSeen {
                if let spacedUntil = current.spacedUntil, now < spacedUntil {
                    return .none
                }
                current.huModeSeen = false
                current.spacedUntil = now.advanced(by: spacing)
                current.requesting = true
                return .rerequest
            }
            return .none
        }

        finished.forEach { $0.cancel() }

        switch decision {
        case .none:
            break
        case .timedOut:
            Task {
                guard !current.hasGranted() else { return }
                try? await current.request()
                let grantedMeanwhile = lock.synchronized { current.granted } || current.mode() == .sabMode
                if current.fallbacks.projectWithoutGrant && !grantedMeanwhile && !current.hasGranted() {
                    current.assumeGranted()
                }
            }
        case .rerequest:
            if let spacedUntil = lock.synchronized({ current.spacedUntil }) {
                arm(current, at: spacedUntil)
            }
            Task {
                try? await current.request()
                lock.synchronized { current.requesting = false }
                evaluate(current)
            }
        }
    }

    private func arm(_ current: Window, at instant: ContinuousClock.Instant) {
        let timer = clock.schedule(at: instant) { [weak self] in self?.evaluate(current) }
        let keep: Bool = lock.synchronized {
            guard !current.closed else { return false }
            current.timers.append(timer)
            return true
        }
        if !keep { timer.cancel() }
    }

    private func close(_ current: Window) {
        let timers = lock.synchronized { closeLocked(current) }
        timers.forEach { $0.cancel() }
    }

    /// Call with ``lock`` held. Returns the window's timers, for the caller to cancel once the
    /// lock is released.
    private func closeLocked(_ current: Window) -> [ClockTimer] {
        current.closed = true
        if window === current { window = nil }
        defer { current.timers = [] }
        return current.timers
    }
}
