// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Single owner of the cluster status bar — of its value **and** of its write order.
///
/// `ACTIVE_INDICATORS_CONTROL` carries the whole bitmask, so a source that wrote only its own bit
/// would clear everybody else's; one set guarded by a lock computes the whole mask on each toggle.
///
/// An unchanged mask is not re-sent: sources publish on every state change — a new track title, a
/// new distance to the next turn — and those would spend a write on the shared ControlPoint for a
/// frame the cluster already has.
///
/// That last decision is what makes ordering load-bearing. Computing the mask under a lock and
/// writing outside it would leave two sources free to compute 0x04 then 0x05 and enqueue their
/// writes the other way round — music starting while a call comes in, the ordinary case — and with
/// no re-send of an unchanged mask, nothing would ever repair it: the cluster would keep the stale
/// bar for the rest of the session. Owning the value is not owning the order, so computing and
/// writing happen together, one operation at a time, in the order they were asked for.
public final class ActiveIndicatorsPublisher: @unchecked Sendable {

    private let screenProjector: any ScreenProjector

    private let lock = NSLock()
    private var active: Set<ActiveIndicator> = []
    private var lastMask = 0

    /// The mask the cluster acknowledged last, or `nil` when a write failed and what it shows is
    /// not known. Only a mask equal to this one is skipped, so a failed write is repaired on the
    /// next publish even when nothing changed in between. ``clear()`` resets it.
    private var projected: Int? = 0

    /// Holds computing and writing together as one operation.
    private let writeOrder = AsyncSerialLock()

    public init(screenProjector: any ScreenProjector) {
        self.screenProjector = screenProjector
    }

    /// The enabled set. It moves in lockstep with ``mask``.
    public var state: Set<ActiveIndicator> {
        lock.synchronized { active }
    }

    /// Bitmask currently projected on the cluster.
    public var mask: Int {
        lock.synchronized { lastMask }
    }

    /// Turns `indicator` on or off and projects the resulting mask when it actually changed.
    public func set(_ indicator: ActiveIndicator, enabled: Bool) async {
        await update { active in
            if enabled {
                active.insert(indicator)
            } else {
                active.remove(indicator)
            }
        }
    }

    /// Replaces the whole enabled set at once, with a single write when the mask changed.
    public func set(_ indicators: Set<ActiveIndicator>) async {
        await update { active in active = indicators }
    }

    /// Reasserts the current mask in the same write order as indicator changes.
    public func refresh() async {
        await writeOrder.withLock {
            await project(mask)
        }
    }

    /// Drops every indicator without writing to the cluster; used when the session ends.
    public func clear() {
        lock.synchronized {
            active = []
            lastMask = 0
            projected = 0
        }
    }

    /// The session's own reset: without it the next session inherits whatever bits survived.
    public func forget() {
        clear()
    }

    private func update(_ change: (inout Set<ActiveIndicator>) -> Void) async {
        await writeOrder.withLock {
            let next: Int? = lock.synchronized {
                change(&active)
                let next = ActiveIndicator.maskOf(active)
                if next != lastMask {
                    lastMask = next
                }
                return next == projected ? nil : next
            }
            guard let next else { return }
            await project(next)
        }
    }

    /// Call with ``writeOrder`` held.
    private func project(_ mask: Int) async {
        let result: Int?
        do {
            _ = try await screenProjector.updateActiveIndicators(mask: mask)
            result = mask
        } catch {
            result = nil
        }
        lock.synchronized { projected = result }
    }
}
