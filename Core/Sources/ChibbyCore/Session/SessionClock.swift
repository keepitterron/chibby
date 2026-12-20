// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The time source of the session layer.
///
/// Every timeout and every periodic job of the session is measured against ``now`` and armed with
/// ``schedule(at:_:)``, never by counting sleeps. A process that was suspended — an iOS app in the
/// background runs only for a few seconds after each Bluetooth event — wakes up with its timers
/// overdue, and each component's `tick()` compares timestamps, so whatever fell due while nothing
/// ran is handled on the next event.
public protocol SessionClock: Sendable {

    /// The current instant. It keeps counting while the process or the device is asleep.
    var now: ContinuousClock.Instant { get }

    /// Runs `action` once, at or after `deadline`, unless the returned timer is cancelled first.
    ///
    /// `action` never runs inside this call, even when `deadline` has already passed, so a caller
    /// may hold its own lock while it schedules.
    @discardableResult
    func schedule(at deadline: ContinuousClock.Instant, _ action: @escaping @Sendable () -> Void) -> ClockTimer
}

extension SessionClock {

    /// Suspends until `deadline`. Throws `CancellationError` when the task is cancelled first.
    public func sleep(until deadline: ContinuousClock.Instant) async throws {
        let sleeper = Sleeper()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                guard sleeper.install(continuation) else { return }
                let timer = schedule(at: deadline) { sleeper.finish(with: nil) }
                sleeper.attach(timer)
            }
        } onCancel: {
            sleeper.finish(with: CancellationError())
        }
    }

    /// Suspends for `duration`, measured from ``now``.
    public func sleep(for duration: Duration) async throws {
        try await sleep(until: now.advanced(by: duration))
    }
}

/// A pending ``SessionClock/schedule(at:_:)``. Cancelling it more than once, or after it fired,
/// does nothing.
public final class ClockTimer: @unchecked Sendable {

    private let lock = NSLock()
    private var onCancel: (@Sendable () -> Void)?

    public init(onCancel: @escaping @Sendable () -> Void) {
        self.onCancel = onCancel
    }

    public func cancel() {
        let action = lock.synchronized { () -> (@Sendable () -> Void)? in
            defer { onCancel = nil }
            return onCancel
        }
        action?()
    }
}

/// The real clock: `ContinuousClock`, which keeps counting while the device sleeps.
public struct SystemClock: SessionClock {

    public init() {}

    public var now: ContinuousClock.Instant { ContinuousClock.now }

    @discardableResult
    public func schedule(at deadline: ContinuousClock.Instant, _ action: @escaping @Sendable () -> Void) -> ClockTimer {
        let task = Task {
            do {
                try await Task.sleep(until: deadline, clock: ContinuousClock())
            } catch {
                return
            }
            action()
        }
        return ClockTimer { task.cancel() }
    }
}

/// A clock that only moves when told to, for deterministic tests.
///
/// ``advance(by:)`` walks through every timer that falls due in the interval, in deadline order,
/// with ``now`` set to each timer's own deadline when it fires, and lets the work those timers
/// started run before moving on. ``skip(by:)`` moves time without firing anything, which is what
/// a suspended process experiences.
public final class ManualClock: SessionClock, @unchecked Sendable {

    private struct Entry {
        let id: Int
        let deadline: ContinuousClock.Instant
        let action: @Sendable () -> Void
    }

    private let lock = NSLock()
    private var current: ContinuousClock.Instant
    private var entries: [Int: Entry] = [:]
    private var nextId = 0

    public init(start: ContinuousClock.Instant = ContinuousClock.now) {
        current = start
    }

    public var now: ContinuousClock.Instant {
        lock.synchronized { current }
    }

    /// How many timers are armed and have not fired yet.
    public var pendingTimerCount: Int {
        lock.synchronized { entries.count }
    }

    @discardableResult
    public func schedule(at deadline: ContinuousClock.Instant, _ action: @escaping @Sendable () -> Void) -> ClockTimer {
        let id = lock.synchronized { () -> Int in
            nextId += 1
            entries[nextId] = Entry(id: nextId, deadline: deadline, action: action)
            return nextId
        }
        return ClockTimer { [weak self] in
            guard let self else { return }
            self.lock.synchronized { _ = self.entries.removeValue(forKey: id) }
        }
    }

    /// Moves time forward by `duration`, firing every timer that falls due on the way.
    public func advance(by duration: Duration) async {
        let target = now.advanced(by: duration)
        while let due = takeNextDue(notAfter: target) {
            for entry in due {
                entry.action()
            }
            await Self.settle()
        }
        lock.synchronized {
            if current < target { current = target }
        }
        await Self.settle()
    }

    /// Moves time forward by `duration` without firing any timer, as if the process had been
    /// suspended for that long. Timers that fell due fire on the next ``advance(by:)``.
    public func skip(by duration: Duration) {
        lock.synchronized { current = current.advanced(by: duration) }
    }

    /// Gives the tasks started by fired timers a chance to run.
    public static func settle() async {
        for _ in 0..<20 { await Task.yield() }
        try? await Task.sleep(nanoseconds: 1_000_000)
        for _ in 0..<20 { await Task.yield() }
    }

    /// Removes and returns every timer due at the earliest deadline not after `target`, with the
    /// clock moved to that deadline; `nil` when nothing is due.
    private func takeNextDue(notAfter target: ContinuousClock.Instant) -> [Entry]? {
        lock.synchronized { () -> [Entry]? in
            guard let earliest = entries.values.map(\.deadline).min(), earliest <= target else { return nil }
            if current < earliest { current = earliest }
            let due = entries.values.filter { $0.deadline <= current }.sorted {
                ($0.deadline, $0.id) < ($1.deadline, $1.id)
            }
            for entry in due { entries.removeValue(forKey: entry.id) }
            return due
        }
    }
}

/// One `sleep(until:)`: resumed exactly once, by the timer or by cancellation.
private final class Sleeper: @unchecked Sendable {

    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var timer: ClockTimer?
    private var finished = false
    private var earlyFailure: Error?

    /// Stores the continuation; `false` when cancellation already arrived, in which case the
    /// continuation has been resumed.
    func install(_ continuation: CheckedContinuation<Void, Error>) -> Bool {
        lock.lock()
        if finished {
            let failure = earlyFailure ?? CancellationError()
            lock.unlock()
            continuation.resume(throwing: failure)
            return false
        }
        self.continuation = continuation
        lock.unlock()
        return true
    }

    func attach(_ timer: ClockTimer) {
        lock.lock()
        if finished {
            lock.unlock()
            timer.cancel()
            return
        }
        self.timer = timer
        lock.unlock()
    }

    func finish(with failure: Error?) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        earlyFailure = failure
        let continuation = self.continuation
        let timer = self.timer
        self.continuation = nil
        self.timer = nil
        lock.unlock()
        timer?.cancel()
        if let failure {
            continuation?.resume(throwing: failure)
        } else {
            continuation?.resume()
        }
    }
}

extension NSLock {
    /// Runs `body` with the lock held.
    @inline(__always)
    func synchronized<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
