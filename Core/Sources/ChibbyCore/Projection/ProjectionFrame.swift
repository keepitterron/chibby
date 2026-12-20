// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Command byte that opens every frame and every receipt.
public enum CommandId: UInt8, CaseIterable, Sendable {
    case mysteryBox = 0x01
    case popUp = 0x02
    case activeIndicatorsControl = 0x03
    case requestSabMode = 0x0A
    case firmwareUpdate = 0x0B

    public var value: UInt8 { rawValue }

    public static func fromValue(_ value: Int) -> CommandId? {
        allCases.first { Int($0.rawValue) == value }
    }
}

/// Body type of a `MYSTERY_BOX` (0x01) frame.
public enum BodyType: UInt8, Sendable {
    case menu = 0x01
    case liveScreen = 0x02

    public var value: UInt8 { rawValue }
}

/// A frame that can be written to the cluster.
public protocol EncodableProjectionFrame: Sendable {
    var commandId: CommandId { get }
    var requestId: Int { get }

    /// The wire bytes of the frame. Throws ``ProjectionError`` when the frame breaks a wire rule.
    func encode() throws -> Data
}

/// Namespace of the frames the cluster accepts.
public enum ProjectionFrame {

    /// Dynamic state card (command 0x01, body type 0x02).
    public struct LiveScreen: EncodableProjectionFrame, Equatable {
        public var requestId: Int
        public var headerBgColorId: ColorId
        public var headerText: String?
        public var headerTextColorId: ColorId?
        public var bodyBgColorId: ColorId
        public var leftActionIconId: IconId
        public var leftActionIconTintColorId: ColorId?
        public var leftActionContentIconId: IconId?
        public var leftActionContentIconTintColorId: ColorId?
        public var leftActionBgColorId: ColorId?
        public var rightActionIconId: IconId
        public var rightActionIconTintColorId: ColorId?
        public var rightActionContentIconId: IconId?
        public var rightActionContentIconTintColorId: ColorId?
        public var rightActionBgColorId: ColorId?
        public var contentBgColorId: ColorId
        public var contentIconId: IconId
        public var contentIconTintColorId: ColorId?
        public var contentTextLine1: String?
        public var contentTextColorIdLine1: ColorId?
        public var contentTextLine2: String?
        public var contentTextColorIdLine2: ColorId?

        public var commandId: CommandId { .mysteryBox }

        public init(
            requestId: Int,
            headerBgColorId: ColorId,
            headerText: String?,
            headerTextColorId: ColorId?,
            bodyBgColorId: ColorId,
            leftActionIconId: IconId,
            leftActionIconTintColorId: ColorId?,
            leftActionContentIconId: IconId?,
            leftActionContentIconTintColorId: ColorId?,
            leftActionBgColorId: ColorId?,
            rightActionIconId: IconId,
            rightActionIconTintColorId: ColorId?,
            rightActionContentIconId: IconId?,
            rightActionContentIconTintColorId: ColorId?,
            rightActionBgColorId: ColorId?,
            contentBgColorId: ColorId,
            contentIconId: IconId,
            contentIconTintColorId: ColorId?,
            contentTextLine1: String?,
            contentTextColorIdLine1: ColorId?,
            contentTextLine2: String?,
            contentTextColorIdLine2: ColorId?
        ) {
            self.requestId = requestId
            self.headerBgColorId = headerBgColorId
            self.headerText = headerText
            self.headerTextColorId = headerTextColorId
            self.bodyBgColorId = bodyBgColorId
            self.leftActionIconId = leftActionIconId
            self.leftActionIconTintColorId = leftActionIconTintColorId
            self.leftActionContentIconId = leftActionContentIconId
            self.leftActionContentIconTintColorId = leftActionContentIconTintColorId
            self.leftActionBgColorId = leftActionBgColorId
            self.rightActionIconId = rightActionIconId
            self.rightActionIconTintColorId = rightActionIconTintColorId
            self.rightActionContentIconId = rightActionContentIconId
            self.rightActionContentIconTintColorId = rightActionContentIconTintColorId
            self.rightActionBgColorId = rightActionBgColorId
            self.contentBgColorId = contentBgColorId
            self.contentIconId = contentIconId
            self.contentIconTintColorId = contentIconTintColorId
            self.contentTextLine1 = contentTextLine1
            self.contentTextColorIdLine1 = contentTextColorIdLine1
            self.contentTextLine2 = contentTextLine2
            self.contentTextColorIdLine2 = contentTextColorIdLine2
        }

        public func encode() throws -> Data { try FrameEncoder.encodeLiveScreen(self) }
    }

    /// Navigable menu screen (command 0x01, body type 0x01).
    public struct MenuScreen: EncodableProjectionFrame, Equatable {
        public var requestId: Int
        public var headerBgColorId: ColorId
        public var headerText: String?
        public var headerTextColorId: ColorId?
        public var bodyBgColorId: ColorId
        public var upActionIconId: IconId
        public var upActionIconTintColorId: ColorId?
        public var downActionIconId: IconId
        public var downActionIconTintColorId: ColorId?
        public var leftActionIconId: IconId
        public var leftActionIconTintColorId: ColorId?
        public var rightActionIconId: IconId
        public var rightActionIconTintColorId: ColorId?
        public var contentIconId: IconId
        public var contentIconTintColorId: ColorId?
        public var contentTextLine1: String?
        public var contentTextColorIdLine1: ColorId?
        public var contentTextLine2: String?
        public var contentTextColorIdLine2: ColorId?

        public var commandId: CommandId { .mysteryBox }

        public init(
            requestId: Int,
            headerBgColorId: ColorId,
            headerText: String?,
            headerTextColorId: ColorId?,
            bodyBgColorId: ColorId,
            upActionIconId: IconId,
            upActionIconTintColorId: ColorId?,
            downActionIconId: IconId,
            downActionIconTintColorId: ColorId?,
            leftActionIconId: IconId,
            leftActionIconTintColorId: ColorId?,
            rightActionIconId: IconId,
            rightActionIconTintColorId: ColorId?,
            contentIconId: IconId,
            contentIconTintColorId: ColorId?,
            contentTextLine1: String?,
            contentTextColorIdLine1: ColorId?,
            contentTextLine2: String?,
            contentTextColorIdLine2: ColorId?
        ) {
            self.requestId = requestId
            self.headerBgColorId = headerBgColorId
            self.headerText = headerText
            self.headerTextColorId = headerTextColorId
            self.bodyBgColorId = bodyBgColorId
            self.upActionIconId = upActionIconId
            self.upActionIconTintColorId = upActionIconTintColorId
            self.downActionIconId = downActionIconId
            self.downActionIconTintColorId = downActionIconTintColorId
            self.leftActionIconId = leftActionIconId
            self.leftActionIconTintColorId = leftActionIconTintColorId
            self.rightActionIconId = rightActionIconId
            self.rightActionIconTintColorId = rightActionIconTintColorId
            self.contentIconId = contentIconId
            self.contentIconTintColorId = contentIconTintColorId
            self.contentTextLine1 = contentTextLine1
            self.contentTextColorIdLine1 = contentTextColorIdLine1
            self.contentTextLine2 = contentTextLine2
            self.contentTextColorIdLine2 = contentTextColorIdLine2
        }

        public func encode() throws -> Data { try FrameEncoder.encodeMenuScreen(self) }
    }

    /// High-priority modal popup (command 0x02).
    public struct PopUp: EncodableProjectionFrame, Equatable {
        public var requestId: Int
        public var bgColorId: ColorId
        public var iconId: IconId
        public var iconTintColorId: ColorId?
        public var text: String?
        public var textColorId: ColorId?
        public var leftActionIconId: IconId
        public var leftActionIconTintColorId: ColorId?
        public var leftActionContentIconId: IconId?
        public var leftActionContentIconTintColorId: ColorId?
        public var leftActionBgColorId: ColorId?
        public var rightActionIconId: IconId
        public var rightActionIconTintColorId: ColorId?
        public var rightActionContentIconId: IconId?
        public var rightActionContentIconTintColorId: ColorId?
        public var rightActionBgColorId: ColorId?

        public var commandId: CommandId { .popUp }

        public init(
            requestId: Int,
            bgColorId: ColorId,
            iconId: IconId,
            iconTintColorId: ColorId?,
            text: String?,
            textColorId: ColorId?,
            leftActionIconId: IconId = .icNone,
            leftActionIconTintColorId: ColorId? = nil,
            leftActionContentIconId: IconId? = nil,
            leftActionContentIconTintColorId: ColorId? = nil,
            leftActionBgColorId: ColorId? = nil,
            rightActionIconId: IconId = .icNone,
            rightActionIconTintColorId: ColorId? = nil,
            rightActionContentIconId: IconId? = nil,
            rightActionContentIconTintColorId: ColorId? = nil,
            rightActionBgColorId: ColorId? = nil
        ) {
            self.requestId = requestId
            self.bgColorId = bgColorId
            self.iconId = iconId
            self.iconTintColorId = iconTintColorId
            self.text = text
            self.textColorId = textColorId
            self.leftActionIconId = leftActionIconId
            self.leftActionIconTintColorId = leftActionIconTintColorId
            self.leftActionContentIconId = leftActionContentIconId
            self.leftActionContentIconTintColorId = leftActionContentIconTintColorId
            self.leftActionBgColorId = leftActionBgColorId
            self.rightActionIconId = rightActionIconId
            self.rightActionIconTintColorId = rightActionIconTintColorId
            self.rightActionContentIconId = rightActionContentIconId
            self.rightActionContentIconTintColorId = rightActionContentIconTintColorId
            self.rightActionBgColorId = rightActionBgColorId
        }

        public func encode() throws -> Data { try FrameEncoder.encodePopUp(self) }
    }

    /// Dismisses the active popup: a `POP_UP` zeroed after the request id.
    public struct DismissModal: EncodableProjectionFrame, Equatable {
        public var requestId: Int

        public var commandId: CommandId { .popUp }

        public init(requestId: Int) {
            self.requestId = requestId
        }

        public func encode() throws -> Data {
            Data([0x02, UInt8(truncatingIfNeeded: requestId), 0x00, 0x00, 0x00])
        }
    }

    /// Sets the permanent indicator icons on the cluster (command 0x03).
    public struct ActiveIndicators: EncodableProjectionFrame, Equatable {
        public var requestId: Int
        public var indicatorMask: Int

        public var commandId: CommandId { .activeIndicatorsControl }

        public init(requestId: Int, indicatorMask: Int) {
            self.requestId = requestId
            self.indicatorMask = indicatorMask
        }

        public func encode() throws -> Data { FrameEncoder.encodeActiveIndicators(self) }
    }

    /// Asks the cluster to switch to SAB mode (command 0x0A). The verdict arrives as a 0x09
    /// notification, never in this request's receipt.
    public struct RequestSabMode: EncodableProjectionFrame, Equatable {
        public var requestId: Int

        public var commandId: CommandId { .requestSabMode }

        public init(requestId: Int) {
            self.requestId = requestId
        }

        public func encode() throws -> Data { FrameEncoder.encodeRequestSabMode(self) }
    }
}
