// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Popups waiting for the modal layer. Higher priority popups leave first; ties are broken by
/// creation time, and by arrival when two were created at the same instant.
public final class PopUpQueue: @unchecked Sendable {

    private struct Entry {
        let popUp: QueuedPopUp
        let arrival: Int
    }

    private let lock = NSLock()
    private var entries: [Entry] = []
    private var arrivals = 0

    public init() {}

    public func enqueue(_ popUp: QueuedPopUp) {
        lock.synchronized {
            entries.append(Entry(popUp: popUp, arrival: arrivals))
            arrivals += 1
        }
    }

    public func poll() -> QueuedPopUp? {
        lock.synchronized {
            guard let index = firstIndex() else { return nil }
            return entries.remove(at: index).popUp
        }
    }

    public func peek() -> QueuedPopUp? {
        lock.synchronized { firstIndex().map { entries[$0].popUp } }
    }

    public var size: Int {
        lock.synchronized { entries.count }
    }

    public func clear() {
        lock.synchronized { entries.removeAll() }
    }

    /// Call with ``lock`` held.
    private func firstIndex() -> Int? {
        entries.indices.min { a, b in
            let lhs = entries[a]
            let rhs = entries[b]
            return (lhs.popUp.priority.rank, lhs.popUp.createdAt, lhs.arrival)
                < (rhs.popUp.priority.rank, rhs.popUp.createdAt, rhs.arrival)
        }
    }
}
