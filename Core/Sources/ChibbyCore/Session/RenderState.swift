// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The lower the ``rank``, the more urgent the popup. Calls take 1 and navigation 100;
/// notifications have no rank of their own, so they sit below both.
public enum PopUpPriority: Int, CaseIterable, Sendable {
    case incomingCall = 1
    case navigationAlert = 100
    case systemNotification = 1000

    public var rank: Int { rawValue }

    public func outranks(_ other: PopUpPriority) -> Bool {
        rank < other.rank
    }
}

/// A popup to project.
///
/// ``icon`` is the content icon, a fixed byte of the POP_UP frame: the emitter always declares it,
/// and there is no fallback to guess one. ``leftActionIcon`` and ``rightActionIcon`` are the two
/// action buttons a POP_UP frame can carry. The popup declares them, the projector does not invent
/// them. A popup that declares neither emits no button block at all.
public struct QueuedPopUp: Equatable, Sendable {
    public var id: String
    public var message: String
    public var icon: IconId
    public var priority: PopUpPriority
    public var duration: Duration
    public var leftActionIcon: IconId?
    public var rightActionIcon: IconId?
    public var createdAt: Date

    /// `icon` must not be `IconId.icNone`: a popup declares its content icon, and IC_NONE would
    /// paint a blank.
    public init(
        id: String,
        message: String,
        icon: IconId,
        priority: PopUpPriority = .systemNotification,
        duration: Duration = .seconds(5),
        leftActionIcon: IconId? = .popupCancel,
        rightActionIcon: IconId? = .popupCancel,
        createdAt: Date = Date()
    ) {
        precondition(icon != .icNone, "A popup declares its content icon: IC_NONE would paint a blank")
        self.id = id
        self.message = message
        self.icon = icon
        self.priority = priority
        self.duration = duration
        self.leftActionIcon = leftActionIcon
        self.rightActionIcon = rightActionIcon
        self.createdAt = createdAt
    }
}

/// What the projector believes the cluster shows.
public enum RenderState: Sendable {

    /// Nothing projected yet, or the projector was stopped.
    case idle

    /// `baseFrame` is the screen under any popup; `activePopUp` the popup on top of it, if any.
    case projecting(baseFrame: any EncodableProjectionFrame, activePopUp: QueuedPopUp?)

    public var isIdle: Bool {
        if case .idle = self { return true }
        return false
    }

    /// The base frame, or `nil` when idle.
    public var baseFrame: (any EncodableProjectionFrame)? {
        if case .projecting(let frame, _) = self { return frame }
        return nil
    }

    /// The popup on top of the base frame, or `nil`.
    public var activePopUp: QueuedPopUp? {
        if case .projecting(_, let popUp) = self { return popUp }
        return nil
    }
}
