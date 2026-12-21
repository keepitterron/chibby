// SPDX-License-Identifier: GPL-3.0-or-later

/// Fate of the last frame written for the mounted page.
public enum MirrorDelivery: Equatable, Sendable {
    /// Written, no Receipt yet.
    case inFlight

    /// The dash acknowledged the frame.
    case confirmed

    /// The dash acknowledged the frame, but it was written on an assumed grant: the dash never said
    /// it handed the screen over and may still be showing its own.
    case handoverUnconfirmed

    /// The dash refused the frame; it still shows the previous one.
    case rejected(status: Int, errorPosition: Int?)

    /// No Receipt, or the write failed some other way.
    case timedOut

    /// No bike is attached: the page runs on the phone only and nothing is written.
    case preview
}

/// Everything the phone needs to draw the dash.
public struct MirrorProjection: Equatable, Sendable {
    public var page: MirrorPage
    public var popUp: MirrorPopUp?

    /// Page names of the whole stack, bottom to top.
    public var trail: [String]

    /// The status bar as the dash shows it.
    public var indicators: Set<ActiveIndicator>
    public var delivery: MirrorDelivery

    /// Identifies this render. A tap can carry it, and is dropped when the page has been rendered
    /// again since: the rider tapped something that is no longer on screen.
    public var renderToken: UInt64

    public init(
        page: MirrorPage,
        popUp: MirrorPopUp? = nil,
        trail: [String] = [],
        indicators: Set<ActiveIndicator> = [],
        delivery: MirrorDelivery = .inFlight,
        renderToken: UInt64 = 0
    ) {
        self.page = page
        self.popUp = popUp
        self.trail = trail
        self.indicators = indicators
        self.delivery = delivery
        self.renderToken = renderToken
    }
}

/// What the phone shows of the dash.
public enum MirrorState: Equatable, Sendable {

    /// The engine is not running.
    case idle

    /// The bike shows its own screens (HU mode): nothing is written and taps are refused.
    /// `handoverPending` is true between a request for the screen and its verdict; `grantOverdue`
    /// once a wait for the grant has run out. The protocol cannot say why the dash kept its screen,
    /// so anything shown on `grantOverdue` is a suggestion, never a diagnosis.
    case clusterOwnsScreen(handoverPending: Bool, grantOverdue: Bool)

    /// A page is mounted, on the dash or, in preview, on the phone only.
    case projecting(MirrorProjection)

    /// The bike shows its own screen and the mirror should say so.
    public var bikeOwnsScreen: Bool {
        if case .clusterOwnsScreen = self { return true }
        return false
    }

    /// No bike attached: the mirror is the only screen.
    public var isPreview: Bool {
        if case .projecting(let projection) = self { return projection.delivery == .preview }
        return false
    }

    /// The mounted projection, or `nil`.
    public var projection: MirrorProjection? {
        if case .projecting(let projection) = self { return projection }
        return nil
    }

    /// The mounted page, or `nil`.
    public var page: MirrorPage? { projection?.page }
}
