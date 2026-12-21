// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A value with its changes: read it with ``value``, follow it with ``updates()``. Setting an equal
/// value changes nothing.
///
/// The app holds one for each thing the recorder needs to know about the phone and sets it from its
/// platform callbacks, on any thread.
public final class ObservableValue<Value: Equatable & Sendable>: @unchecked Sendable {

    private let lock = NSLock()
    private var current: Value
    private var observers: [Int: AsyncStream<Value>.Continuation] = [:]
    private var nextId = 0

    public init(_ value: Value) {
        current = value
    }

    deinit {
        for observer in observers.values { observer.finish() }
    }

    public var value: Value {
        get { lock.synchronized { current } }
        set {
            lock.synchronized {
                guard newValue != current else { return }
                current = newValue
                for observer in observers.values { observer.yield(newValue) }
            }
        }
    }

    /// The current value now, then its changes. A slow reader sees the latest value, not every one
    /// in between.
    public func updates() -> AsyncStream<Value> {
        let (stream, continuation) = AsyncStream.makeStream(of: Value.self, bufferingPolicy: .bufferingNewest(1))
        let id = lock.synchronized { () -> Int in
            nextId += 1
            observers[nextId] = continuation
            continuation.yield(current)
            return nextId
        }
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            self.lock.synchronized { _ = self.observers.removeValue(forKey: id) }
        }
        return stream
    }
}
