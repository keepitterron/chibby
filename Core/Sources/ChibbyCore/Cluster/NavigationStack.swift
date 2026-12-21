// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Double navigation stack: a default stack holding the browsing history and an interrupt stack of
/// absolute priority holding pages that took the screen without the rider asking.
public final class NavigationStack<Element>: @unchecked Sendable {

    private var defaultStack: [Element] = []
    private var interruptStack: [Element] = []
    private let lock = NSLock()

    public init() {}

    /// Total number of pages held across both stacks.
    public var size: Int {
        lock.synchronized { defaultStack.count + interruptStack.count }
    }

    public var isEmpty: Bool { size == 0 }

    public var hasInterrupt: Bool {
        lock.synchronized { !interruptStack.isEmpty }
    }

    /// Whether the default stack holds a root page. An interruption does not count as one: with only
    /// an interruption up there is nothing to fall back to.
    public var hasRoot: Bool {
        lock.synchronized { !defaultStack.isEmpty }
    }

    /// Pushes onto the interrupt stack while an interruption is active, onto the default one
    /// otherwise.
    public func push(_ item: Element) {
        lock.synchronized { appendToActive(item) }
    }

    public func peek() -> Element? {
        lock.synchronized { interruptStack.last ?? defaultStack.last }
    }

    /// The whole stack, bottom to top, resolved in the same order as ``peek()``: the default stack
    /// first and the interrupt stack after, so the last element is always the page ``peek()``
    /// hands over. A copy, not a live view.
    public func snapshot() -> [Element] {
        lock.synchronized { defaultStack + interruptStack }
    }

    /// Pops the top page. The root of the default stack is never popped: there is nothing to fall
    /// back to, and an empty stack would leave the dash with no frame to project.
    @discardableResult
    public func pop() -> Element? {
        lock.synchronized {
            if !interruptStack.isEmpty {
                return interruptStack.removeLast()
            }
            guard defaultStack.count > 1 else { return nil }
            return defaultStack.removeLast()
        }
    }

    /// Replaces the top page of the active stack and returns the one it displaced.
    @discardableResult
    public func replace(_ item: Element) -> Element? {
        lock.synchronized {
            if !interruptStack.isEmpty {
                let previous = interruptStack.removeLast()
                interruptStack.append(item)
                return previous
            }
            let previous = defaultStack.popLast()
            defaultStack.append(item)
            return previous
        }
    }

    /// Installs the root of the default stack, bypassing the interrupt stack ``push(_:)`` would
    /// choose, so a root installed while an interruption is up lands underneath it. A no-op when a
    /// root is already there: this establishes the floor, it does not replace it.
    public func installRoot(_ item: Element) {
        lock.synchronized {
            if defaultStack.isEmpty { defaultStack.append(item) }
        }
    }

    /// Injects a page in the absolute priority stack. The first interruption drops the pages on top
    /// of the default stack that discard their state on resume: they could not be resumed anyway.
    public func interrupt(_ item: Element) {
        lock.synchronized {
            if interruptStack.isEmpty {
                while defaultStack.count > 1,
                      let top = defaultStack.last as? any PageProvider,
                      top.onResumeBehavior == .discard {
                    defaultStack.removeLast()
                }
            }
            interruptStack.append(item)
        }
    }

    /// Drops the whole interrupt stack and hands control back to the default one.
    public func clearInterrupt() {
        lock.synchronized { interruptStack.removeAll() }
    }

    /// Clears the interruptions and unwinds the default stack down to its root.
    @discardableResult
    public func resetToRoot() -> Element? {
        lock.synchronized {
            interruptStack.removeAll()
            if defaultStack.count > 1 {
                defaultStack.removeSubrange(1...)
            }
            return defaultStack.last
        }
    }

    public func clear() {
        lock.synchronized {
            interruptStack.removeAll()
            defaultStack.removeAll()
        }
    }

    /// Call with ``lock`` held.
    private func appendToActive(_ item: Element) {
        if interruptStack.isEmpty {
            defaultStack.append(item)
        } else {
            interruptStack.append(item)
        }
    }
}
