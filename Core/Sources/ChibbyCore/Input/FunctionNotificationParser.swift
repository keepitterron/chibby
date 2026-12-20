// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Decodes the first byte of a FunctionNotification into a ``HandlebarEvent``.
public enum FunctionNotificationParser {

    /// `nil` for an empty payload or a code outside 1...10.
    public static func parse(_ payload: Data?) -> HandlebarEvent? {
        guard let code = payload?.first else { return nil }

        switch code {
        case 1...8:
            guard let function = FunctionId.fromValue(Int(code)) else { return nil }
            return .buttonPressed(function)
        case 9:
            return .modeChanged(.sabMode)
        case 10:
            return .modeChanged(.huMode)
        default:
            return nil
        }
    }
}
