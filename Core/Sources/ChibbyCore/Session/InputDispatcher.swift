// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Whether the engine may write to the screen, and on whose word.
///
/// ``confirmed`` and ``none`` are the cluster's SAB mode and HU mode. ``assumed`` is the one state
/// the BTU never reported: the rider opted into projecting once the opening window closed without
/// a 0x09.
public enum ScreenGrant: Sendable {
    case none
    case assumed
    case confirmed
}

/// Turns FunctionNotification payloads into handlebar events and owns the dashboard mode.
///
/// The mode is what the BTU last notified: only a FunctionNotification changes it. A Receipt of
/// REQUEST_SAB_MODE acknowledges the command, never the handover.
public final class InputDispatcher: @unchecked Sendable {

    private let gateway: ControlPointGateway

    private let lock = NSLock()
    private var mode: DashboardMode = .huMode

    /// Sole owner of the grant. Written from three places, all under ``lock``: ``receive(functionNotification:)``,
    /// ``assumeSabMode()`` and ``reset()``.
    private var grant: ScreenGrant = .none

    /// Whether a 0x09 arrived in this session.
    private var grantedThisSession = false

    private let broadcaster = EventBroadcaster<HandlebarEvent>(bufferingPolicy: .bufferingOldest(64))

    public init(gateway: ControlPointGateway) {
        self.gateway = gateway
    }

    /// The mode the BTU last notified.
    public var currentMode: DashboardMode {
        lock.synchronized { mode }
    }

    /// What the engine projects by. Follows ``currentMode`` unless ``assumeSabMode()`` was called.
    public var screenGrant: ScreenGrant {
        lock.synchronized { grant }
    }

    /// Whether the BTU granted SAB mode (a 0x09) at any point of this session.
    public var hasGrantedThisSession: Bool {
        lock.synchronized { grantedThisSession }
    }

    /// A new subscription to every handlebar event decoded from now on, mode changes included.
    public func events() -> AsyncStream<HandlebarEvent> {
        broadcaster.subscribe()
    }

    /// Decodes a FunctionNotification payload, updates the mode and the grant on a mode change,
    /// and publishes the event. Returns the event, or `nil` for a payload outside 1...10, which
    /// changes nothing.
    @discardableResult
    public func receive(functionNotification payload: Data) -> HandlebarEvent? {
        guard let event = FunctionNotificationParser.parse(payload) else { return nil }
        if case .modeChanged(let notified) = event {
            onModeNotified(notified)
        }
        broadcaster.emit(event)
        return event
    }

    /// Lets the engine project although no 0x09 arrived. Refused, returning `false`, once the BTU
    /// has granted SAB mode in this session: after that the screen is wherever the rider left it.
    ///
    /// A HU mode notification does not undo it, because the assumption is made against a BTU that
    /// is already saying HU mode. It ends with a 0x09, which confirms it, or with the session.
    public func assumeSabMode() -> Bool {
        lock.synchronized {
            if grantedThisSession || grant != .none {
                return false
            }
            grant = .assumed
            return true
        }
    }

    /// Writes `[0x0A, requestId]` and waits for its Receipt. Nothing is discarded while it is in
    /// flight: the HU mode the BTU pushes on subscription arrives then, and it is the cluster's
    /// current mode, delivered as state.
    ///
    /// The Receipt acknowledges the command, never the handover. The cluster keeps the screen until
    /// it says otherwise with a MODE_SAB (0x09) FunctionNotification, the single source of truth
    /// for the mode.
    public func requestSabMode(requestId: Int) async throws {
        let frame = ProjectionFrame.RequestSabMode(requestId: requestId)
        _ = try await gateway.dispatch(commandId: .requestSabMode, requestId: requestId, payload: try frame.encode())
    }

    /// Session over: back to HU mode with no grant, so a retained SAB mode cannot leak into the
    /// next connection. No screen ownership without a live session.
    public func reset() {
        lock.synchronized {
            mode = .huMode
            grantedThisSession = false
            grant = .none
        }
    }

    /// Ends every event subscription.
    public func finish() {
        broadcaster.finish()
    }

    private func onModeNotified(_ notified: DashboardMode) {
        lock.synchronized {
            mode = notified
            switch notified {
            case .sabMode:
                // A 0x09 after projecting without it confirms the assumed grant.
                grantedThisSession = true
                grant = .confirmed
            case .huMode:
                // HU mode while projecting without a 0x09 keeps the assumed grant.
                if grant != .assumed {
                    grant = .none
                }
            }
        }
    }
}
