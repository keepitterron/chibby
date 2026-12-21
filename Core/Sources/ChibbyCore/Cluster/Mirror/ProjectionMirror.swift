// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Sole owner of the mirrored state.
///
/// One rule governs every method here: **only ``publishPage(_:trail:)`` mounts a page.** The other
/// publishers describe a page already on screen, so on any other state they are dropped instead of
/// promoting the mirror into a projection the dash never reached.
///
/// ``state`` is readable synchronously; ``updates()`` streams it, starting with the current value,
/// and only when it changed.
public final class ProjectionMirror: @unchecked Sendable {

    private let lock = NSLock()
    private var current: MirrorState = .idle
    private var renders: UInt64 = 0

    /// The status bar as last published, kept while no page is mounted: the dash gets the mask
    /// whoever owns the screen, so the first page mounts with what the dash already shows.
    private var latestIndicators: Set<ActiveIndicator> = []

    private var continuations: [Int: AsyncStream<MirrorState>.Continuation] = [:]
    private var nextSubscriber = 0

    public init() {}

    public var state: MirrorState {
        lock.synchronized { current }
    }

    /// The current state, then every change, newest first when the reader falls behind.
    public func updates() -> AsyncStream<MirrorState> {
        let (stream, continuation) = AsyncStream.makeStream(of: MirrorState.self, bufferingPolicy: .bufferingNewest(8))
        let id: Int = lock.synchronized {
            nextSubscriber += 1
            continuations[nextSubscriber] = continuation
            continuation.yield(current)
            return nextSubscriber
        }
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            self.lock.synchronized { _ = self.continuations.removeValue(forKey: id) }
        }
        return stream
    }

    /// The bike's own screens own the dash.
    ///
    /// Says **where the screen is**, not whether a request was answered: an outstanding
    /// ``markHandoverRequested()`` survives, and so does an overdue grant, because a re-delivery of
    /// the current mode is not a verdict. Coming from anywhere else both flags start down.
    public func publishClusterOwnsScreen() {
        update { current in
            if case .clusterOwnsScreen = current { return current }
            return .clusterOwnsScreen(handoverPending: false, grantOverdue: false)
        }
    }

    /// The dash did not grant the screen: the handover button goes back to the rider.
    public func clearPendingHandover() {
        update { current in
            if case .clusterOwnsScreen(true, let overdue) = current {
                return .clusterOwnsScreen(handoverPending: false, grantOverdue: overdue)
            }
            return current
        }
    }

    /// A refusal is as good a reason to fix the state as the mode itself: a dash that refuses the
    /// screen is a dash that owns it.
    public func publishHandoverDenied() {
        update { _ in .clusterOwnsScreen(handoverPending: false, grantOverdue: false) }
    }

    /// The wait for the grant ran out. Only meaningful while the dash owns the screen; anywhere else
    /// it is dropped.
    public func publishGrantOverdue() {
        update { current in
            if case .clusterOwnsScreen = current {
                return .clusterOwnsScreen(handoverPending: false, grantOverdue: true)
            }
            return current
        }
    }

    /// A request for the screen is out and its verdict has not come back. Only meaningful while the
    /// dash owns the screen; a new request starts with no overdue grant.
    public func markHandoverRequested() {
        update { current in
            if case .clusterOwnsScreen = current {
                return .clusterOwnsScreen(handoverPending: true, grantOverdue: false)
            }
            return current
        }
    }

    /// Mounts `page` with its navigation `trail`. The delivery resets to ``MirrorDelivery/inFlight``
    /// while the indicators and the modal carry over. Returns the render token of this mount.
    @discardableResult
    public func publishPage(_ page: MirrorPage, trail: [String]) -> UInt64 {
        var token: UInt64 = 0
        update { current in
            renders += 1
            token = renders
            let previous = current.projection
            return .projecting(MirrorProjection(
                page: page,
                popUp: previous?.popUp,
                trail: trail,
                indicators: previous?.indicators ?? latestIndicators,
                delivery: .inFlight,
                renderToken: token
            ))
        }
        return token
    }

    /// Fate of the frame written for the page mounted with `renderToken`.
    public func publishDelivery(_ renderToken: UInt64, _ delivery: MirrorDelivery) {
        updateProjecting { projection in
            if projection.renderToken == renderToken { projection.delivery = delivery }
        }
    }

    /// Raises the modal layer over the page, or drops it with `nil`.
    public func publishPopUp(_ popUp: MirrorPopUp?) {
        updateProjecting { $0.popUp = popUp }
    }

    /// Replaces the whole status bar set.
    public func publishIndicators(_ indicators: Set<ActiveIndicator>) {
        lock.synchronized { latestIndicators = indicators }
        updateProjecting { $0.indicators = indicators }
    }

    /// The engine stopped.
    public func clear() {
        lock.synchronized { latestIndicators = [] }
        update { _ in .idle }
    }

    private func updateProjecting(_ change: (inout MirrorProjection) -> Void) {
        update { current in
            guard case .projecting(var projection) = current else { return current }
            change(&projection)
            return .projecting(projection)
        }
    }

    private func update(_ transform: (MirrorState) -> MirrorState) {
        lock.synchronized {
            let next = transform(current)
            guard next != current else { return }
            current = next
            for id in continuations.keys.sorted() {
                continuations[id]?.yield(next)
            }
        }
    }
}

extension MirrorDelivery {

    /// Translates the outcome of a base screen write into what the rider is shown about it.
    ///
    /// No silent default: anything the write path can throw beyond the two projection failures is a
    /// frame the dash never acknowledged, which is what ``timedOut`` means to the rider.
    ///
    /// - Parameter handoverConfirmed: false when the frame went out on an assumed grant. A Receipt
    ///   then proves the dash took the bytes and nothing about the screen.
    public static func of(_ result: Result<Void, Error>, handoverConfirmed: Bool = true) -> MirrorDelivery {
        switch result {
        case .success:
            return handoverConfirmed ? .confirmed : .handoverUnconfirmed
        case .failure(let error as ProjectionRejectedError):
            return .rejected(status: error.status, errorPosition: error.errorPosition)
        case .failure:
            return .timedOut
        }
    }
}
