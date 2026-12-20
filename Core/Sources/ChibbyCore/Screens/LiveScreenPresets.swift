// SPDX-License-Identifier: GPL-3.0-or-later

/// Factory presets for constructing standardized ``ProjectionFrame/LiveScreen`` instances.
///
/// **No copy of its own.** Headers and other words arrive as parameters, so the caller decides
/// the language the rider reads.
///
/// Every screen is shaded from a single feature triple — `color`, `colorDark`, `colorLight`
/// (music is orange):
///
/// - `headerBgColorId` and `bodyBgColorId` both take `color`,
/// - `contentBgColorId` takes `colorDark`,
/// - the action backgrounds take `colorLight`,
/// - the action arrows are tinted `pureBlack`, as on menus.
///
/// A live screen shows **either** a content icon **or** a second line of content text, never
/// both: the cluster rejects the pair with `status=0x0C` pointing at the `contentIconId` byte.
/// Presets whose second line is a parameter therefore drop the icon exactly when that line is
/// filled.
public enum LiveScreenPresets {

    /// Now-playing screen: title and artist, play/pause on the left action and next on the right.
    /// An empty `title` shows `header` in its place; an empty `artist` leaves the second line out.
    public static func music(
        requestId: Int,
        header: String,
        title: String,
        artist: String,
        playing: Bool
    ) -> ProjectionFrame.LiveScreen {
        let playPauseIcon: IconId = playing ? .livePause : .livePlay
        // The substitute for a missing title *is* the name of the page.
        let cleanTitle = title.isEmpty ? header : title
        return ProjectionFrame.LiveScreen(
            requestId: requestId,
            headerBgColorId: .orange,
            headerText: header,
            headerTextColorId: .pureWhite,
            bodyBgColorId: .orange,
            leftActionIconId: .liveArrowLeft,
            leftActionIconTintColorId: .pureBlack,
            leftActionContentIconId: playPauseIcon,
            leftActionContentIconTintColorId: .pureWhite,
            leftActionBgColorId: .orangeLight,
            rightActionIconId: .liveArrowRight,
            rightActionIconTintColorId: .pureBlack,
            rightActionContentIconId: .liveNext,
            rightActionContentIconTintColorId: .pureWhite,
            rightActionBgColorId: .orangeLight,
            contentBgColorId: .orangeDark,
            contentIconId: .icNone,
            contentIconTintColorId: nil,
            contentTextLine1: cleanTitle,
            contentTextColorIdLine1: .pureWhite,
            contentTextLine2: artist,
            contentTextColorIdLine2: artist.isEmpty ? nil : .pureWhite
        )
    }

    /// Music page while the player is being reached: a loading icon and no actions.
    public static func musicLoading(requestId: Int, header: String) -> ProjectionFrame.LiveScreen {
        ProjectionFrame.LiveScreen(
            requestId: requestId,
            headerBgColorId: .orange,
            headerText: header,
            headerTextColorId: .pureWhite,
            bodyBgColorId: .orange,
            leftActionIconId: .icNone,
            leftActionIconTintColorId: nil,
            leftActionContentIconId: nil,
            leftActionContentIconTintColorId: nil,
            leftActionBgColorId: nil,
            rightActionIconId: .icNone,
            rightActionIconTintColorId: nil,
            rightActionContentIconId: nil,
            rightActionContentIconTintColorId: nil,
            rightActionBgColorId: nil,
            contentBgColorId: .orangeDark,
            contentIconId: .loading,
            contentIconTintColorId: .pureWhite,
            contentTextLine1: "",
            contentTextColorIdLine1: nil,
            contentTextLine2: "",
            contentTextColorIdLine2: nil
        )
    }

    /// Music page when the player cannot be reached: a warning icon and a cancel action.
    public static func musicError(requestId: Int, header: String) -> ProjectionFrame.LiveScreen {
        ProjectionFrame.LiveScreen(
            requestId: requestId,
            headerBgColorId: .orange,
            headerText: header,
            headerTextColorId: .pureWhite,
            bodyBgColorId: .orange,
            leftActionIconId: .liveArrowLeft,
            leftActionIconTintColorId: .pureBlack,
            leftActionContentIconId: .liveCancelOneButton,
            leftActionContentIconTintColorId: .pureWhite,
            leftActionBgColorId: .orangeLight,
            rightActionIconId: .icNone,
            rightActionIconTintColorId: nil,
            rightActionContentIconId: nil,
            rightActionContentIconTintColorId: nil,
            rightActionBgColorId: nil,
            contentBgColorId: .orangeDark,
            contentIconId: .dfuWarning,
            contentIconTintColorId: .pureWhite,
            contentTextLine1: "",
            contentTextColorIdLine1: nil,
            contentTextLine2: "",
            contentTextColorIdLine2: nil
        )
    }

    /// A fully black screen with no text, icons or actions.
    public static func idle(requestId: Int) -> ProjectionFrame.LiveScreen {
        ProjectionFrame.LiveScreen(
            requestId: requestId,
            headerBgColorId: .pureBlack,
            headerText: "",
            headerTextColorId: nil,
            bodyBgColorId: .pureBlack,
            leftActionIconId: .icNone,
            leftActionIconTintColorId: nil,
            leftActionContentIconId: nil,
            leftActionContentIconTintColorId: nil,
            leftActionBgColorId: nil,
            rightActionIconId: .icNone,
            rightActionIconTintColorId: nil,
            rightActionContentIconId: nil,
            rightActionContentIconTintColorId: nil,
            rightActionBgColorId: nil,
            contentBgColorId: .pureBlack,
            contentIconId: .icNone,
            contentIconTintColorId: nil,
            contentTextLine1: "",
            contentTextColorIdLine1: nil,
            contentTextLine2: "",
            contentTextColorIdLine2: nil
        )
    }
}
