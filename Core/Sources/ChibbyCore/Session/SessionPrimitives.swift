// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Hands every event to every live subscription, in the order the events were emitted, with no
/// replay: a subscription sees only what is emitted after it was taken.
final class EventBroadcaster<Event: Sendable>: @unchecked Sendable {

    private let lock = NSLock()
    private let bufferingPolicy: AsyncStream<Event>.Continuation.BufferingPolicy
    private var continuations: [Int: AsyncStream<Event>.Continuation] = [:]
    private var nextId = 0
    private var finished = false

    init(bufferingPolicy: AsyncStream<Event>.Continuation.BufferingPolicy) {
        self.bufferingPolicy = bufferingPolicy
    }

    /// A new subscription. It is registered before this returns, so nothing emitted afterwards is
    /// missed even if iteration starts later. Already finished when the broadcaster is.
    func subscribe() -> AsyncStream<Event> {
        let (stream, continuation) = AsyncStream.makeStream(of: Event.self, bufferingPolicy: bufferingPolicy)
        let id: Int? = lock.synchronized {
            guard !finished else { return nil }
            nextId += 1
            continuations[nextId] = continuation
            return nextId
        }
        guard let id else {
            continuation.finish()
            return stream
        }
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            self.lock.synchronized { _ = self.continuations.removeValue(forKey: id) }
        }
        return stream
    }

    func emit(_ event: Event) {
        let targets = lock.synchronized { continuations.sorted { $0.key < $1.key }.map(\.value) }
        for continuation in targets {
            continuation.yield(event)
        }
    }

    /// Ends every subscription; later subscriptions end at once.
    func finish() {
        let targets = lock.synchronized { () -> [AsyncStream<Event>.Continuation] in
            finished = true
            defer { continuations = [:] }
            return Array(continuations.values)
        }
        for continuation in targets {
            continuation.finish()
        }
    }
}

/// A lock that can be held across suspension points, granted in the order it was asked for.
final class AsyncSerialLock: @unchecked Sendable {

    private let lock = NSLock()
    private var held = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if held {
                waiters.append(continuation)
                lock.unlock()
            } else {
                held = true
                lock.unlock()
                continuation.resume()
            }
        }
    }

    func release() {
        lock.lock()
        if waiters.isEmpty {
            held = false
            lock.unlock()
        } else {
            let next = waiters.removeFirst()
            lock.unlock()
            next.resume()
        }
    }

    func withLock<T>(_ body: () async throws -> T) async rethrows -> T {
        await acquire()
        defer { release() }
        return try await body()
    }
}
