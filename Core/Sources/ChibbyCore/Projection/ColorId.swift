// SPDX-License-Identifier: GPL-3.0-or-later

/// An sRGB triple, one byte per channel.
public struct RGB: Hashable, Sendable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8

    public init(_ red: UInt8, _ green: UInt8, _ blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

/// The 19 canonical colours, ids 0 through 18. 17 are registered as reassignable palette slots;
/// `pureWhite` (0) and `pureBlack` (1) are fixed cluster colours and are not registered.
public enum ColorId: UInt8, CaseIterable, Sendable {
    case pureWhite = 0
    case pureBlack = 1
    case negative = 2
    case positive = 3
    case greenLight = 4
    case green = 5
    case greenDark = 6
    case purpleLight = 7
    case purple = 8
    case purpleDark = 9
    case blueLight = 10
    case blue = 11
    case blueDark = 12
    case orangeLight = 13
    case orange = 14
    case orangeDark = 15
    case greyLight = 16
    case grey = 17
    case greyDark = 18

    /// The byte the frame carries.
    public var id: UInt8 { rawValue }

    /// The colour the slot is painted with unless the palette reassigns it.
    public var defaultRgb: RGB {
        switch self {
        case .pureWhite: return RGB(0xFF, 0xFF, 0xFF)
        case .pureBlack: return RGB(0x00, 0x00, 0x00)
        case .negative: return RGB(0xD6, 0x47, 0x47)
        case .positive: return RGB(0x38, 0xA8, 0x43)
        case .greenLight: return RGB(0x30, 0x9A, 0x87)
        case .green: return RGB(0x24, 0x73, 0x65)
        case .greenDark: return RGB(0x0B, 0x27, 0x22)
        case .purpleLight: return RGB(0x78, 0x46, 0xA3)
        case .purple: return RGB(0x57, 0x32, 0x7A)
        case .purpleDark: return RGB(0x27, 0x16, 0x37)
        case .blueLight: return RGB(0x45, 0x7A, 0xB1)
        case .blue: return RGB(0x34, 0x5C, 0x86)
        case .blueDark: return RGB(0x12, 0x1F, 0x2C)
        case .orangeLight: return RGB(0xD8, 0x84, 0x2B)
        case .orange: return RGB(0xAA, 0x69, 0x27)
        case .orangeDark: return RGB(0x4C, 0x28, 0x0A)
        case .greyLight: return RGB(0x71, 0x71, 0x71)
        case .grey: return RGB(0x4B, 0x4B, 0x4B)
        case .greyDark: return RGB(0x27, 0x27, 0x27)
        }
    }
}
