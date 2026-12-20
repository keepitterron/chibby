// SPDX-License-Identifier: GPL-3.0-or-later

/// Permanent status icons of the cluster top bar, carried as a bitmask by
/// `ACTIVE_INDICATORS_CONTROL` (0x03).
public enum ActiveIndicator: Int, CaseIterable, Sendable {
    case phone = 0x01
    case navigation = 0x02
    case music = 0x04
    case message = 0x08
    case mute = 0x10
    case noNetwork = 0x20

    /// The bit this indicator lights in the mask.
    public var bit: Int { rawValue }

    /// OR-combines `indicators` into the single bitmask the frame carries.
    public static func maskOf<S: Sequence>(_ indicators: S) -> Int where S.Element == ActiveIndicator {
        indicators.reduce(0) { $0 | $1.bit }
    }
}
