// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// What a page does with its internal state when it is resumed after being covered by another page
/// or by a modal interruption.
public enum ResumeBehavior: Sendable {
    /// Keeps the previous internal state, e.g. the cursor position of a list.
    case retain

    /// Rebuilds the page from scratch. A page that discards is dropped from under an interruption.
    case discard
}

/// The base screen a page renders: a live screen or a menu. Popups are not pages; they belong to the
/// modal layer.
public enum PageFrame: Equatable, Sendable {
    case live(ProjectionFrame.LiveScreen)
    case menu(ProjectionFrame.MenuScreen)

    public var requestId: Int {
        switch self {
        case .live(let frame): return frame.requestId
        case .menu(let frame): return frame.requestId
        }
    }

    public var headerText: String? {
        switch self {
        case .live(let frame): return frame.headerText
        case .menu(let frame): return frame.headerText
        }
    }

    public var headerBgColorId: ColorId {
        switch self {
        case .live(let frame): return frame.headerBgColorId
        case .menu(let frame): return frame.headerBgColorId
        }
    }

    public var contentTextLine1: String? {
        switch self {
        case .live(let frame): return frame.contentTextLine1
        case .menu(let frame): return frame.contentTextLine1
        }
    }

    public var contentTextLine2: String? {
        switch self {
        case .live(let frame): return frame.contentTextLine2
        case .menu(let frame): return frame.contentTextLine2
        }
    }

    public var contentIconId: IconId {
        switch self {
        case .live(let frame): return frame.contentIconId
        case .menu(let frame): return frame.contentIconId
        }
    }

    public var contentIconTintColorId: ColorId? {
        switch self {
        case .live(let frame): return frame.contentIconTintColorId
        case .menu(let frame): return frame.contentIconTintColorId
        }
    }

    /// The live screen, or `nil` for a menu.
    public var live: ProjectionFrame.LiveScreen? {
        if case .live(let frame) = self { return frame }
        return nil
    }

    /// The menu, or `nil` for a live screen.
    public var menu: ProjectionFrame.MenuScreen? {
        if case .menu(let frame) = self { return frame }
        return nil
    }

    /// The wire bytes of the frame.
    public func encode() throws -> Data {
        switch self {
        case .live(let frame): return try frame.encode()
        case .menu(let frame): return try frame.encode()
        }
    }
}

/// A single screen of the dash: it renders itself as a frame and translates handlebar presses into
/// navigation actions.
///
/// Pages are reference types because the engine tells them apart by identity: the same instance
/// claimed again is a redraw, a different one is a new mount.
public protocol PageProvider: AnyObject, Sendable {

    /// Stable identifier used in the mirror's trail and in diagnostics.
    var name: String { get }

    var onResumeBehavior: ResumeBehavior { get }

    /// Whether the page has nothing left to show. The engine pops a finished page before it would
    /// paint it; the root page stays whatever it says.
    var isFinished: Bool { get }

    func render(requestId: Int) -> PageFrame

    func onInput(_ functionId: FunctionId) -> NavigationAction

    /// Semantic twin of ``render(requestId:)`` for the phone's mirror. Built from the same state, at
    /// the same instant, by the same instance, so the mirror and the projected frame cannot
    /// disagree.
    ///
    /// Deliberately without a default implementation: a page the mirror cannot reach is a function
    /// the rider has on the handlebar and not on the phone.
    func mirror() -> MirrorPage
}

extension PageProvider {
    public var isFinished: Bool { false }
}

/// The request id a page renders with when it is only being read for the mirror.
///
/// The mirror never reaches the wire, so no Receipt is ever matched against this frame and no id of
/// the projection counter is spent on it.
public let mirrorRequestId = 0
