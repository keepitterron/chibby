// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A page that takes the screen without the rider asking for it.
///
/// The engine mounts what this emits on the interrupt stack of ``NavigationStack``, so the page
/// receives presses through the one path every page uses: an external event never gets an input
/// route of its own, and the mirror cannot label one thing while the engine does another.
public protocol InterruptSource: Sendable {

    /// The page that must hold the interrupt stack right now, or `nil` to withdraw it.
    ///
    /// Emitting the **same instance** again means the page's own state moved and the frame has to
    /// be redrawn, so the engine redraws instead of mounting a second copy.
    func interrupting() -> AsyncStream<(any PageProvider)?>
}

/// Nothing ever claims the screen.
public struct NoInterruptions: InterruptSource {

    public init() {}

    public func interrupting() -> AsyncStream<(any PageProvider)?> {
        AsyncStream { $0.finish() }
    }
}

/// Several claims on one screen, resolved by the order they are given in: the first source with a
/// claim wins, and when it withdraws, the next claim still standing surfaces on its own.
///
/// A source that never emits counts as no claim, so one silent source cannot mute the rest. Equal
/// consecutive claims are not swallowed: re-emitting the same instance is how a page asks for a
/// redraw.
public struct PriorityInterruptSource: InterruptSource {

    private let sources: [any InterruptSource]

    public init(_ sources: [any InterruptSource]) {
        self.sources = sources
    }

    public func interrupting() -> AsyncStream<(any PageProvider)?> {
        let sources = self.sources
        return AsyncStream { continuation in
            let claims = ClaimTable(count: sources.count)
            let tasks = sources.enumerated().map { index, source in
                Task {
                    for await claim in source.interrupting() {
                        claims.set(index, claim) { continuation.yield($0) }
                    }
                }
            }
            continuation.onTermination = { _ in
                tasks.forEach { $0.cancel() }
            }
        }
    }

    /// The latest claim of every source.
    private final class ClaimTable: @unchecked Sendable {
        private let lock = NSLock()
        private var claims: [(any PageProvider)?]

        init(count: Int) {
            claims = Array(repeating: nil, count: count)
        }

        /// Records `claim` for `index` and hands the winning claim to `publish`, under the lock so
        /// two sources moving at once publish in the order they were recorded.
        func set(_ index: Int, _ claim: (any PageProvider)?, publish: ((any PageProvider)?) -> Void) {
            lock.synchronized {
                claims[index] = claim
                publish(claims.lazy.compactMap { $0 }.first)
            }
        }
    }
}

/// Composes several sources in descending priority order: the first non-`nil` claim wins.
public func combineInterruptSources(_ sources: any InterruptSource...) -> any InterruptSource {
    PriorityInterruptSource(sources)
}
