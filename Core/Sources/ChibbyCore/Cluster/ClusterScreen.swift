// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The dash as the page engine sees it: somewhere to put a base screen and a popup, and the word on
/// whether the dash shows them. ``DashSession`` is the implementation.
///
/// ``show(_:)`` may be called while ``screenGrant`` is ``ScreenGrant/none``: the screen is then
/// remembered and written once the dash grants it, never while the bike shows its own screens.
public protocol ClusterScreen: AnyObject, Sendable {

    /// Whether screens are written, and on whose word.
    var screenGrant: ScreenGrant { get }

    /// The status bar the dash shows.
    var activeIndicators: Set<ActiveIndicator> { get }

    /// Shows `frame` as the base screen; returns once the dash acknowledged it, or at once while the
    /// dash owns the screen. Throws when the dash refused the frame or never answered.
    func show(_ frame: PageFrame) async throws

    func showPopUp(_ popUp: QueuedPopUp) async throws

    func dismissPopUp() async throws

    /// Forgets what the dash is believed to show, so the next base screen is written even if it
    /// equals the last one.
    func invalidateShownBase()
}

extension DashSession: ClusterScreen {

    public var activeIndicators: Set<ActiveIndicator> {
        indicators.state
    }

    public func show(_ frame: PageFrame) async throws {
        switch frame {
        case .live(let live): try await show(live)
        case .menu(let menu): try await show(menu)
        }
    }

    public func invalidateShownBase() {
        projector.invalidateShownBase()
    }
}
