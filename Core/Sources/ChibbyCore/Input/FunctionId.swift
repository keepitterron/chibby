// SPDX-License-Identifier: GPL-3.0-or-later

/// Handlebar functions, numbered as the FunctionNotification byte carries them.
public enum FunctionId: UInt8, CaseIterable, Sendable {
    case previous = 1
    case next = 2
    case back = 3
    case select = 4
    case volumeUp = 5
    case volumeDown = 6
    case volumeMute = 7
    case menu = 8
    case modeSab = 9
    case modeHu = 10

    public var value: UInt8 { rawValue }

    public static func fromValue(_ value: Int) -> FunctionId? {
        allCases.first { Int($0.rawValue) == value }
    }
}
