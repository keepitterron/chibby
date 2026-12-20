// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Writes screens, popups and the status bar to the cluster.
public protocol ScreenProjector: AnyObject, Sendable {

    var renderState: RenderState { get }

    /// Writes `frame` as the base screen. A frame identical to the one the cluster is known to show
    /// (request id aside) is not written again; its earlier Receipt is returned.
    func updateBaseScreen(_ frame: any EncodableProjectionFrame) async throws -> Receipt

    /// Forgets what the cluster is believed to show, so the next base frame is written even if it
    /// equals the last one. For the caller that learns the earlier frames may not have been painted.
    func invalidateShownBase()

    func postPopUp(_ popUp: QueuedPopUp) async throws -> Receipt

    func dismissActivePopUp() async throws

    func updateActiveIndicators(mask: Int) async throws -> Receipt
}

/// The ``ScreenProjector`` that writes through a ``ControlPointGateway``.
public final class DefaultScreenProjector: ScreenProjector, @unchecked Sendable {

    private let requestIdGenerator: RequestIdGenerator
    private let gateway: ControlPointGateway

    private let lock = NSLock()
    private var _renderState: RenderState = .idle
    private var currentBaseFrame: (any EncodableProjectionFrame)?

    /// What the cluster is showing as the base screen, as written minus the request id, and the
    /// Receipt it got. `nil` whenever that is not known: before the first frame, after a failed
    /// write, across a popup and outside SAB mode.
    private var shownBase: Data?
    private var shownBaseReceipt: Receipt?

    /// Bumped every time ``shownBase`` is forgotten. A base frame records itself as shown only if
    /// nothing forgot it while it waited for its Receipt: a popup or a mode change in that window
    /// means the cluster is no longer showing it.
    private var shownBaseGeneration = 0
    private var activePopUp: QueuedPopUp?

    public init(requestIdGenerator: RequestIdGenerator, gateway: ControlPointGateway) {
        self.requestIdGenerator = requestIdGenerator
        self.gateway = gateway
    }

    public var renderState: RenderState {
        lock.synchronized { _renderState }
    }

    /// Feeds the dashboard mode the cluster notified. Outside SAB mode the cluster shows nothing of
    /// ours, so the shown base is forgotten.
    public func modeChanged(_ mode: DashboardMode) {
        if mode != .sabMode {
            lock.synchronized { forgetShownBase() }
        }
    }

    /// Back to idle, forgetting the base frame, the shown base and the popup.
    public func stop() {
        lock.synchronized {
            _renderState = .idle
            currentBaseFrame = nil
            forgetShownBase()
            activePopUp = nil
        }
    }

    public func invalidateShownBase() {
        lock.synchronized { forgetShownBase() }
    }

    public func updateBaseScreen(_ frame: any EncodableProjectionFrame) async throws -> Receipt {
        let payload = try frame.encode()
        let content = Self.withoutRequestId(payload)

        let decision: (shown: Receipt?, generation: Int) = lock.synchronized {
            if let shownReceipt = shownBaseReceipt, shownBase == content {
                currentBaseFrame = frame
                _renderState = .projecting(baseFrame: frame, activePopUp: activePopUp)
                return (shownReceipt, shownBaseGeneration)
            }
            forgetShownBase()
            return (nil, shownBaseGeneration)
        }
        if let shown = decision.shown {
            // Base screen frame unchanged: the cluster already shows it.
            return shown
        }
        let generation = decision.generation

        let receipt = try await gateway.dispatch(commandId: frame.commandId, requestId: frame.requestId, payload: payload)

        lock.synchronized {
            if generation == shownBaseGeneration {
                shownBase = content
                shownBaseReceipt = receipt
            }
            currentBaseFrame = frame
            _renderState = .projecting(baseFrame: frame, activePopUp: activePopUp)
        }
        return receipt
    }

    public func postPopUp(_ popUp: QueuedPopUp) async throws -> Receipt {
        // The buttons belong to the popup, not to this method: a navigation alert must not be
        // painted "hang up / answer". The tint and the background follow the side: NEGATIVE on the
        // left, POSITIVE on the right. A side the popup leaves out writes IC_NONE, and the encoder
        // then omits the whole block.
        let frame = ProjectionFrame.PopUp(
            requestId: requestIdGenerator.nextId(),
            bgColorId: .pureBlack,
            iconId: popUp.icon,
            iconTintColorId: .pureWhite,
            text: popUp.message,
            textColorId: popUp.message.isEmpty ? nil : .pureWhite,
            leftActionIconId: popUp.leftActionIcon ?? .icNone,
            leftActionIconTintColorId: popUp.leftActionIcon.map { _ in .negative },
            leftActionBgColorId: popUp.leftActionIcon.map { _ in .negative },
            rightActionIconId: popUp.rightActionIcon ?? .icNone,
            rightActionIconTintColorId: popUp.rightActionIcon.map { _ in .positive },
            rightActionBgColorId: popUp.rightActionIcon.map { _ in .positive }
        )

        let payload = try frame.encode()
        lock.synchronized { forgetShownBase() }

        let receipt = try await gateway.dispatch(commandId: frame.commandId, requestId: frame.requestId, payload: payload)

        lock.synchronized {
            activePopUp = popUp
            let base: any EncodableProjectionFrame = currentBaseFrame ?? frame
            _renderState = .projecting(baseFrame: base, activePopUp: popUp)
        }
        // The auto-dismiss after `popUp.duration` belongs to the layer that owns the popup queue
        // and the page underneath. A timer here would dismiss the modal behind its back.
        return receipt
    }

    /// Dismisses the active popup. The dismiss packet is a projection frame like any other, so it
    /// goes through the same queue and its Receipt is awaited and validated.
    public func dismissActivePopUp() async throws {
        lock.synchronized {
            activePopUp = nil
            forgetShownBase()
        }

        let frame = ProjectionFrame.DismissModal(requestId: requestIdGenerator.nextId())
        _ = try await gateway.dispatch(commandId: frame.commandId, requestId: frame.requestId, payload: try frame.encode())

        lock.synchronized {
            if let base = currentBaseFrame {
                _renderState = .projecting(baseFrame: base, activePopUp: nil)
            } else {
                _renderState = .idle
            }
        }
    }

    /// Queues the ACTIVE_INDICATORS_CONTROL frame for `mask` and writes it as soon as the wire is
    /// free. No second projection frame may be written until the one in flight has been
    /// acknowledged or its watchdog has expired.
    public func updateActiveIndicators(mask: Int) async throws -> Receipt {
        let frame = ProjectionFrame.ActiveIndicators(requestId: requestIdGenerator.nextId(), indicatorMask: mask)
        // The status bar lives on top of whatever page is mounted, so neither the base frame nor
        // the render state change here.
        return try await gateway.dispatch(commandId: frame.commandId, requestId: frame.requestId, payload: try frame.encode())
    }

    /// Call with ``lock`` held.
    private func forgetShownBase() {
        shownBase = nil
        shownBaseReceipt = nil
        shownBaseGeneration += 1
    }

    /// Byte 1 of every frame is its request id, the one byte a repaint always changes.
    private static func withoutRequestId(_ payload: Data) -> Data {
        var copy = Data(payload)
        if copy.count > 1 {
            copy[copy.startIndex + 1] = 0
        }
        return copy
    }
}
