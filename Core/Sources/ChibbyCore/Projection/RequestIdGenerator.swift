// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Thread-safe monotonic request id generator for correlating projection frames with receipts.
/// Wraps around safely within 1...255: the id after 255 (or anything above it) is 1.
public final class RequestIdGenerator: @unchecked Sendable {

    private let lock = NSLock()
    private var counter: Int

    public init(initialValue: Int = 1) {
        counter = initialValue
    }

    /// Returns the current id and advances the counter.
    public func nextId() -> Int {
        lock.lock()
        defer { lock.unlock() }
        let current = counter
        counter = current >= 255 ? 1 : current + 1
        return current
    }

    /// Restarts the sequence at 1.
    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        counter = 1
    }
}
