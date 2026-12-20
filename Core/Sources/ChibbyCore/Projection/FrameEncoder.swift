// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Serialises projection frames to the bytes written on the DataCommunication characteristic.
public enum FrameEncoder {

    /// An omittable tint reaches the wire only when its icon is present, so the presence of the
    /// icon *is* what tells the cluster whether the next byte is a tint. An inconsistent pair
    /// silently shortens or lengthens the frame and shifts every field after it, which the cluster
    /// reports as `INVALID_PARAMETERS` at whatever offset the shift finally lands on.
    private static func requireConsistentTint(_ slot: String, _ iconId: IconId, _ tintColorId: ColorId?) throws {
        try require(
            (iconId != .icNone) == (tintColorId != nil),
            "\(slot) icon id and its tint colour id are inconsistent: "
                + "the tint must be present exactly when the icon is"
        )
    }

    private static func byte(_ requestId: Int) -> UInt8 {
        UInt8(truncatingIfNeeded: requestId)
    }

    public static func encodeLiveScreen(_ frame: ProjectionFrame.LiveScreen) throws -> Data {
        let hasLeftAction = frame.leftActionIconId != .icNone
        if hasLeftAction {
            try require(
                frame.leftActionIconTintColorId != nil
                    && frame.leftActionContentIconId != nil
                    && frame.leftActionContentIconTintColorId != nil
                    && frame.leftActionBgColorId != nil,
                "Left action requires all 4 attributes (tint, contentIcon, contentTint, bgColor) when leftActionIconId != IC_NONE"
            )
        } else {
            try require(
                frame.leftActionIconTintColorId == nil
                    && frame.leftActionContentIconId == nil
                    && frame.leftActionContentIconTintColorId == nil
                    && frame.leftActionBgColorId == nil,
                "Left action attributes must be null when leftActionIconId == IC_NONE"
            )
        }

        let hasRightAction = frame.rightActionIconId != .icNone
        if hasRightAction {
            try require(
                frame.rightActionIconTintColorId != nil
                    && frame.rightActionContentIconId != nil
                    && frame.rightActionContentIconTintColorId != nil
                    && frame.rightActionBgColorId != nil,
                "Right action requires all 4 attributes (tint, contentIcon, contentTint, bgColor) when rightActionIconId != IC_NONE"
            )
        } else {
            try require(
                frame.rightActionIconTintColorId == nil
                    && frame.rightActionContentIconId == nil
                    && frame.rightActionContentIconTintColorId == nil
                    && frame.rightActionBgColorId == nil,
                "Right action attributes must be null when rightActionIconId == IC_NONE"
            )
        }

        try requireConsistentTint("Content icon", frame.contentIconId, frame.contentIconTintColorId)

        var out: [UInt8] = []

        out.append(CommandId.mysteryBox.value)
        out.append(byte(frame.requestId))
        out.append(frame.headerBgColorId.id)
        try ProjectionBuffer.putTlvText(&out, text: frame.headerText, colorId: frame.headerTextColorId, maxBytes: ProjectionBuffer.maxTextBytes)
        out.append(BodyType.liveScreen.value)
        out.append(frame.bodyBgColorId.id)
        out.append(frame.leftActionIconId.id)
        ProjectionBuffer.putIdOrOmit(&out, frame.leftActionIconTintColorId?.id)
        ProjectionBuffer.putIdOrOmit(&out, frame.leftActionContentIconId?.id)
        ProjectionBuffer.putIdOrOmit(&out, frame.leftActionContentIconTintColorId?.id)
        ProjectionBuffer.putIdOrOmit(&out, frame.leftActionBgColorId?.id)
        out.append(frame.rightActionIconId.id)
        ProjectionBuffer.putIdOrOmit(&out, frame.rightActionIconTintColorId?.id)
        ProjectionBuffer.putIdOrOmit(&out, frame.rightActionContentIconId?.id)
        ProjectionBuffer.putIdOrOmit(&out, frame.rightActionContentIconTintColorId?.id)
        ProjectionBuffer.putIdOrOmit(&out, frame.rightActionBgColorId?.id)
        out.append(frame.contentBgColorId.id)
        out.append(frame.contentIconId.id)
        ProjectionBuffer.putIdOrOmit(&out, frame.contentIconTintColorId?.id)
        try ProjectionBuffer.putTlvText(&out, text: frame.contentTextLine1, colorId: frame.contentTextColorIdLine1, maxBytes: ProjectionBuffer.maxTextBytes)
        try ProjectionBuffer.putTlvText(&out, text: frame.contentTextLine2, colorId: frame.contentTextColorIdLine2, maxBytes: ProjectionBuffer.maxTextBytes)

        return Data(out)
    }

    public static func encodeMenuScreen(_ frame: ProjectionFrame.MenuScreen) throws -> Data {
        try requireConsistentTint("Up action", frame.upActionIconId, frame.upActionIconTintColorId)
        try requireConsistentTint("Down action", frame.downActionIconId, frame.downActionIconTintColorId)
        try requireConsistentTint("Left action", frame.leftActionIconId, frame.leftActionIconTintColorId)
        try requireConsistentTint("Right action", frame.rightActionIconId, frame.rightActionIconTintColorId)
        try requireConsistentTint("Content icon", frame.contentIconId, frame.contentIconTintColorId)

        var out: [UInt8] = []

        out.append(CommandId.mysteryBox.value)
        out.append(byte(frame.requestId))
        out.append(frame.headerBgColorId.id)
        try ProjectionBuffer.putTlvText(&out, text: frame.headerText, colorId: frame.headerTextColorId, maxBytes: ProjectionBuffer.maxTextBytes)
        out.append(BodyType.menu.value)
        out.append(frame.bodyBgColorId.id)
        out.append(frame.upActionIconId.id)
        ProjectionBuffer.putIdOrOmit(&out, frame.upActionIconTintColorId?.id)
        out.append(frame.downActionIconId.id)
        ProjectionBuffer.putIdOrOmit(&out, frame.downActionIconTintColorId?.id)
        out.append(frame.leftActionIconId.id)
        ProjectionBuffer.putIdOrOmit(&out, frame.leftActionIconTintColorId?.id)
        out.append(frame.rightActionIconId.id)
        ProjectionBuffer.putIdOrOmit(&out, frame.rightActionIconTintColorId?.id)
        out.append(frame.contentIconId.id)
        ProjectionBuffer.putIdOrOmit(&out, frame.contentIconTintColorId?.id)
        try ProjectionBuffer.putTlvText(&out, text: frame.contentTextLine1, colorId: frame.contentTextColorIdLine1, maxBytes: ProjectionBuffer.maxTextBytes)
        try ProjectionBuffer.putTlvText(&out, text: frame.contentTextLine2, colorId: frame.contentTextColorIdLine2, maxBytes: ProjectionBuffer.maxTextBytes)

        return Data(out)
    }

    public static func encodePopUp(_ frame: ProjectionFrame.PopUp) throws -> Data {
        let hasLeft = ProjectionBuffer.isPresent(frame.leftActionIconId)
        let hasRight = ProjectionBuffer.isPresent(frame.rightActionIconId)

        if hasRight && !hasLeft {
            throw ProjectionError("right action requires left action")
        }

        var out: [UInt8] = []

        out.append(CommandId.popUp.value)
        out.append(byte(frame.requestId))
        out.append(frame.bgColorId.id)
        out.append(frame.iconId.id)
        ProjectionBuffer.putIdOrOmit(&out, frame.iconTintColorId?.id)
        try ProjectionBuffer.putTlvText(&out, text: frame.text, colorId: frame.textColorId, maxBytes: ProjectionBuffer.maxPopupTextBytes)

        // Optional action block: 0, 6 or 10 bytes, zero-filled rather than omitted.
        if hasLeft {
            ProjectionBuffer.putIdOrZero(&out, frame.leftActionIconId.id)
            ProjectionBuffer.putIdOrZero(&out, frame.leftActionIconTintColorId?.id)
            ProjectionBuffer.putIdOrZero(&out, frame.leftActionContentIconId?.id)
            ProjectionBuffer.putIdOrZero(&out, frame.leftActionContentIconTintColorId?.id)
            ProjectionBuffer.putIdOrZero(&out, frame.leftActionBgColorId?.id)
            ProjectionBuffer.putIdOrZero(&out, frame.rightActionIconId.id)

            if hasRight {
                ProjectionBuffer.putIdOrZero(&out, frame.rightActionIconTintColorId?.id)
                ProjectionBuffer.putIdOrZero(&out, frame.rightActionContentIconId?.id)
                ProjectionBuffer.putIdOrZero(&out, frame.rightActionContentIconTintColorId?.id)
                ProjectionBuffer.putIdOrZero(&out, frame.rightActionBgColorId?.id)
            }
        }

        return Data(out)
    }

    /// The mask's low byte carries the indicator bits; the high byte is 0xFF for a negative mask
    /// and 0x00 otherwise.
    public static func encodeActiveIndicators(_ frame: ProjectionFrame.ActiveIndicators) -> Data {
        let highByte: UInt8 = frame.indicatorMask < 0 ? 0xFF : 0x00
        let bitmask = UInt8(truncatingIfNeeded: frame.indicatorMask)
        return Data([
            CommandId.activeIndicatorsControl.value,
            byte(frame.requestId),
            highByte,
            bitmask,
        ])
    }

    public static func encodeRequestSabMode(_ frame: ProjectionFrame.RequestSabMode) -> Data {
        Data([CommandId.requestSabMode.value, byte(frame.requestId)])
    }
}
