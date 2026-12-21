// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Arbitrates modal popups by priority on top of a ``PopUpQueue``: a higher priority popup preempts
/// the one on screen, which waits in the queue; when the queue drains the page underneath comes
/// back.
///
/// A popup lives for its own ``QueuedPopUp/duration``. The expiry belongs here, the only place that
/// knows the queue and the page underneath; it is armed on the session clock and also caught up by
/// ``tick()``, so a process that was suspended dismisses an overdue popup on its next wake.
///
/// Not thread-safe on its own: the engine calls it from its single serial section, and
/// ``runSerially`` is how an expiry gets back into that section.
public final class PopupManager: @unchecked Sendable {

    /// The screen to write to; `nil` in preview, where the popup lives in the mirror only.
    public var screen: () -> (any ClusterScreen)?

    /// Re-projects the page covered by the modal once the queue drains.
    public var onRestoreBase: () async -> Void

    /// How an expiry gets to run: the engine wraps it in its serial section. By default it runs in a
    /// task of its own.
    public var runSerially: @Sendable (@escaping @Sendable () async -> Void) -> Void = { work in
        Task { await work() }
    }

    public private(set) var activePopUp: QueuedPopUp?

    private let mirror: ProjectionMirror
    private let clock: any SessionClock
    private let queue: PopUpQueue
    private var expiry: (deadline: ContinuousClock.Instant, generation: Int, timer: ClockTimer)?
    private var generation = 0

    public init(
        screen: @escaping () -> (any ClusterScreen)?,
        onRestoreBase: @escaping () async -> Void,
        mirror: ProjectionMirror,
        clock: any SessionClock,
        queue: PopUpQueue = PopUpQueue()
    ) {
        self.screen = screen
        self.onRestoreBase = onRestoreBase
        self.mirror = mirror
        self.clock = clock
        self.queue = queue
    }

    public func post(_ popUp: QueuedPopUp) async {
        guard let active = activePopUp else {
            await present(popUp)
            return
        }
        if popUp.priority.outranks(active.priority) {
            queue.enqueue(active)
            await present(popUp)
        } else {
            queue.enqueue(popUp)
        }
    }

    /// Takes the press while a modal is on screen: `SELECT` and `BACK` dismiss it, anything else is
    /// swallowed. Returns `false` when there is no modal and the page should get the press.
    public func onInput(_ functionId: FunctionId) async -> Bool {
        guard activePopUp != nil else { return false }
        switch functionId {
        case .select, .back:
            await dismissActive()
        default:
            break
        }
        return true
    }

    public func dismissActive() async {
        guard activePopUp != nil else { return }
        activePopUp = nil
        stopExpiry()
        mirror.publishPopUp(nil)

        // A failed dismiss is not fatal: the next base screen covers it.
        try? await screen()?.dismissPopUp()

        if let next = queue.poll() {
            await present(next)
        } else {
            await onRestoreBase()
        }
    }

    /// Dismisses the active popup if its time is up.
    public func tick() async {
        guard let expiry, clock.now >= expiry.deadline else { return }
        await dismissActive()
    }

    /// Drops the modal, the queue and the expiry, without writing anything.
    public func clear() {
        activePopUp = nil
        stopExpiry()
        queue.clear()
    }

    private func present(_ popUp: QueuedPopUp) async {
        activePopUp = popUp
        mirror.publishPopUp(Self.mirrorOf(popUp))
        try? await screen()?.showPopUp(popUp)
        armExpiry(for: popUp)
    }

    private func armExpiry(for popUp: QueuedPopUp) {
        stopExpiry()
        generation += 1
        let armed = generation
        let deadline = clock.now.advanced(by: popUp.duration)
        let timer = clock.schedule(at: deadline) { [weak self] in
            guard let self else { return }
            self.runSerially { [weak self] in
                guard let self, self.expiry?.generation == armed else { return }
                await self.dismissActive()
            }
        }
        expiry = (deadline, armed, timer)
    }

    private func stopExpiry() {
        expiry?.timer.cancel()
        expiry = nil
    }

    /// The mirrored modal declares what ``onInput(_:)`` does, and that is all a modal does:
    /// dismiss, on either side.
    static func mirrorOf(_ popUp: QueuedPopUp) -> MirrorPopUp {
        MirrorPopUp(
            id: popUp.id,
            message: popUp.message,
            icon: popUp.icon,
            priority: popUp.priority,
            actions: [
                MirrorAction(.dismiss, .back, .left),
                MirrorAction(.dismiss, .select, .right),
            ]
        )
    }
}
