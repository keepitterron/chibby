// SPDX-License-Identifier: GPL-3.0-or-later

/// Effect a page requests on the navigation stack after handling an input.
///
/// Two actions carrying pages are equal only when they carry the same page instance.
public enum NavigationAction: Sendable, Equatable {

    /// Pushes a subpage on top of the active stack.
    case next(any PageProvider)

    /// Pops the top page and restores the one underneath.
    case pop

    /// Swaps the page on top without touching the rest of the history.
    case replace(any PageProvider)

    /// Injects a page in the absolute priority stack.
    case interrupt(any PageProvider)

    /// Clears every stack and returns to the root page.
    case reset

    /// Leaves the stack untouched and re-projects the active page.
    case invalidate

    /// The press was consumed without any visible effect.
    case none

    /// The page an action carries, if any.
    public var page: (any PageProvider)? {
        switch self {
        case .next(let page), .replace(let page), .interrupt(let page): return page
        case .pop, .reset, .invalidate, .none: return nil
        }
    }

    public static func == (lhs: NavigationAction, rhs: NavigationAction) -> Bool {
        switch (lhs, rhs) {
        case (.next(let a), .next(let b)), (.replace(let a), .replace(let b)), (.interrupt(let a), .interrupt(let b)):
            return a === b
        case (.pop, .pop), (.reset, .reset), (.invalidate, .invalidate), (.none, .none):
            return true
        default:
            return false
        }
    }
}
