// SPDX-License-Identifier: GPL-3.0-or-later

/// What an action means to the rider, independent of which physical button carries it. The phone
/// maps each token to a label and a symbol; the engine knows neither.
public enum MirrorActionToken: String, Sendable, CaseIterable {
    // Carousel and stack
    case carouselPrevious, carouselNext, open, goBack, openRootMenu

    // Media
    case play, pause, nextTrack, previousTrack, playPlaylist

    // Volume, shared by every page that owns a volume control
    case volumeUp, volumeDown, volumeMute

    // Page specific
    case refreshWeather

    // Modal layer
    case dismiss
}

/// Where the action sits on the mirrored card. A layout hint for the phone, and unique within a
/// page: two actions sharing a slot have no place to be drawn.
///
/// ``header`` is reserved for the escape back to the root carousel, which every page maps to `MENU`.
public enum MirrorSlot: String, Sendable, CaseIterable {
    case left, right, primary, up, down, header
}

/// One touch target of the mirror. A tap sends exactly ``functionId`` as a press, through the same
/// path a handlebar press takes.
///
/// ``aliases`` holds the other functions the page routes to the same effect. They are declared so
/// no button is silently unreachable from the phone, without the mirror painting a duplicate zone
/// for each one.
public struct MirrorAction: Equatable, Sendable {
    public var token: MirrorActionToken
    public var functionId: FunctionId
    public var slot: MirrorSlot
    public var aliases: Set<FunctionId>
    public var enabled: Bool

    public init(
        _ token: MirrorActionToken,
        _ functionId: FunctionId,
        _ slot: MirrorSlot,
        aliases: Set<FunctionId> = [],
        enabled: Bool = true
    ) {
        self.token = token
        self.functionId = functionId
        self.slot = slot
        self.aliases = aliases
        self.enabled = enabled
    }
}

/// Which kind of frame the page projects, so the phone can lay it out like the dash does.
public enum MirrorPageKind: Sendable {
    /// A live screen: header, two action blocks and a content area.
    case live

    /// A menu screen: header, four arrows and a content area.
    case menu
}

/// One action block of a live screen as the dash paints it: the arrow, the icon inside it and the
/// block's background.
public struct MirrorActionBlock: Equatable, Sendable {
    public var arrow: IconId
    public var arrowTint: ColorId?
    public var icon: IconId?
    public var iconTint: ColorId?
    public var background: ColorId?

    public init(arrow: IconId, arrowTint: ColorId?, icon: IconId?, iconTint: ColorId?, background: ColorId?) {
        self.arrow = arrow
        self.arrowTint = arrowTint
        self.icon = icon
        self.iconTint = iconTint
        self.background = background
    }
}

/// The arrows of a menu screen; `nil` where the frame carries `IC_NONE`.
public struct MirrorMenuArrows: Equatable, Sendable {
    public var up: IconId?
    public var down: IconId?
    public var left: IconId?
    public var right: IconId?
    public var tint: ColorId?

    public init(up: IconId?, down: IconId?, left: IconId?, right: IconId?, tint: ColorId?) {
        self.up = up
        self.down = down
        self.left = left
        self.right = right
        self.tint = tint
    }
}

/// Where the cursor of a list stands: `index` of `count`, zero based.
public struct MirrorMenuPosition: Equatable, Sendable {
    public var index: Int
    public var count: Int

    public init(index: Int, count: Int) {
        self.index = index
        self.count = count
    }
}

/// Semantic twin of the frame currently mounted on the dash.
///
/// ``title`` and ``lines`` are the very strings the dash received, cut where the dash cuts them. Every colour is
/// a ``ColorId``: ``ColorId/defaultRgb`` gives the colour the dash paints it with.
public struct MirrorPage: Equatable, Sendable {
    public var pageName: String
    public var kind: MirrorPageKind

    /// The header text.
    public var title: String?

    /// The non-empty content lines, top to bottom.
    public var lines: [String]

    /// The header background, the page's feature colour.
    public var accent: ColorId

    public var headerTextColor: ColorId?
    public var bodyColor: ColorId

    /// The content area background of a live screen; `nil` on a menu, whose content sits on the body.
    public var contentColor: ColorId?

    /// The colour of each entry of ``lines``, in the same order.
    public var lineColors: [ColorId?]

    /// The content icon, `nil` when the frame carries `IC_NONE`.
    public var contentIcon: IconId?
    public var contentIconTint: ColorId?

    /// The two action blocks of a live screen; `nil` on a menu or where the block is empty.
    public var leftBlock: MirrorActionBlock?
    public var rightBlock: MirrorActionBlock?

    /// The arrows of a menu screen; `nil` on a live screen.
    public var menuArrows: MirrorMenuArrows?

    /// The cursor of a list page; `nil` on a page that is not a list.
    public var menuPosition: MirrorMenuPosition?

    public var actions: [MirrorAction]

    public init(
        pageName: String,
        kind: MirrorPageKind = .live,
        title: String?,
        lines: [String],
        accent: ColorId,
        headerTextColor: ColorId? = .pureWhite,
        bodyColor: ColorId? = nil,
        contentColor: ColorId? = nil,
        lineColors: [ColorId?]? = nil,
        contentIcon: IconId? = nil,
        contentIconTint: ColorId? = nil,
        leftBlock: MirrorActionBlock? = nil,
        rightBlock: MirrorActionBlock? = nil,
        menuArrows: MirrorMenuArrows? = nil,
        menuPosition: MirrorMenuPosition? = nil,
        actions: [MirrorAction]
    ) {
        self.pageName = pageName
        self.kind = kind
        self.title = title
        self.lines = lines
        self.accent = accent
        self.headerTextColor = headerTextColor
        self.bodyColor = bodyColor ?? accent
        self.contentColor = contentColor
        self.lineColors = lineColors ?? lines.map { _ in .pureWhite }
        self.contentIcon = contentIcon
        self.contentIconTint = contentIconTint
        self.leftBlock = leftBlock
        self.rightBlock = rightBlock
        self.menuArrows = menuArrows
        self.menuPosition = menuPosition
        self.actions = actions
    }

    /// The action a tap on `slot` sends, if the page declares one there.
    public func action(at slot: MirrorSlot) -> MirrorAction? {
        actions.first { $0.slot == slot }
    }

    /// Projects a rendered frame onto a mirror page: the header, the non-empty content lines, the
    /// colours and the icons are read off the frame rather than rebuilt, so a page cannot change
    /// what it projects and forget to change what it mirrors.
    public static func of(
        _ pageName: String,
        frame: PageFrame,
        actions: [MirrorAction],
        menuPosition: MirrorMenuPosition? = nil
    ) -> MirrorPage {
        switch frame {
        case .live(let live):
            let content = contentLines(
                (live.contentTextLine1, live.contentTextColorIdLine1),
                (live.contentTextLine2, live.contentTextColorIdLine2)
            )
            return MirrorPage(
                pageName: pageName,
                kind: .live,
                title: live.headerText.map(TextBudget.line.fit),
                lines: content.map(\.0),
                accent: live.headerBgColorId,
                headerTextColor: live.headerTextColorId,
                bodyColor: live.bodyBgColorId,
                contentColor: live.contentBgColorId,
                lineColors: content.map(\.1),
                contentIcon: present(live.contentIconId),
                contentIconTint: live.contentIconTintColorId,
                leftBlock: block(
                    live.leftActionIconId, live.leftActionIconTintColorId, live.leftActionContentIconId,
                    live.leftActionContentIconTintColorId, live.leftActionBgColorId
                ),
                rightBlock: block(
                    live.rightActionIconId, live.rightActionIconTintColorId, live.rightActionContentIconId,
                    live.rightActionContentIconTintColorId, live.rightActionBgColorId
                ),
                menuPosition: menuPosition,
                actions: actions
            )
        case .menu(let menu):
            let content = contentLines(
                (menu.contentTextLine1, menu.contentTextColorIdLine1),
                (menu.contentTextLine2, menu.contentTextColorIdLine2)
            )
            let tint = menu.upActionIconTintColorId ?? menu.downActionIconTintColorId
                ?? menu.leftActionIconTintColorId ?? menu.rightActionIconTintColorId
            return MirrorPage(
                pageName: pageName,
                kind: .menu,
                title: menu.headerText.map(TextBudget.line.fit),
                lines: content.map(\.0),
                accent: menu.headerBgColorId,
                headerTextColor: menu.headerTextColorId,
                bodyColor: menu.bodyBgColorId,
                contentColor: nil,
                lineColors: content.map(\.1),
                contentIcon: present(menu.contentIconId),
                contentIconTint: menu.contentIconTintColorId,
                menuArrows: MirrorMenuArrows(
                    up: present(menu.upActionIconId),
                    down: present(menu.downActionIconId),
                    left: present(menu.leftActionIconId),
                    right: present(menu.rightActionIconId),
                    tint: tint
                ),
                menuPosition: menuPosition,
                actions: actions
            )
        }
    }

    private static func present(_ icon: IconId) -> IconId? {
        icon == .icNone ? nil : icon
    }

    private static func block(
        _ arrow: IconId,
        _ arrowTint: ColorId?,
        _ icon: IconId?,
        _ iconTint: ColorId?,
        _ background: ColorId?
    ) -> MirrorActionBlock? {
        guard arrow != .icNone else { return nil }
        return MirrorActionBlock(
            arrow: arrow,
            arrowTint: arrowTint,
            icon: icon.flatMap(present),
            iconTint: iconTint,
            background: background
        )
    }

    private static func contentLines(
        _ line1: (String?, ColorId?),
        _ line2: (String?, ColorId?)
    ) -> [(String, ColorId?)] {
        [line1, line2].compactMap { text, color in
            guard let text, !text.isEmpty else { return nil }
            return (TextBudget.line.fit(text), color)
        }
    }
}

/// Modal layer mirrored above the page. While it is up every page action is inert: the modal layer
/// takes the press before the page sees it.
public struct MirrorPopUp: Equatable, Sendable {
    public var id: String
    public var message: String
    public var icon: IconId
    public var priority: PopUpPriority
    public var actions: [MirrorAction]

    public init(id: String, message: String, icon: IconId, priority: PopUpPriority, actions: [MirrorAction]) {
        self.id = id
        self.message = message
        self.icon = icon
        self.priority = priority
        self.actions = actions
    }
}
