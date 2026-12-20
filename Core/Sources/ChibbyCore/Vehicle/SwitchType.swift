// SPDX-License-Identifier: GPL-3.0-or-later

/// Handlebar switchgear variant reported by the SwitchType characteristic. The names say nothing
/// about how many directions the switchgear has because the protocol does not either.
public enum SwitchType: Int, CaseIterable, Sendable {
    /// Code 0. A real value that bikes report, not a placeholder.
    case reserved = 0x00
    case typeA = 0x01
    case typeB = 0x02
    /// The wire sentinel, 0xFF, and the fallback for any other code.
    case unknown = 0xFF

    /// The byte the characteristic carries.
    public var code: Int { rawValue }

    public static func fromCode(_ code: Int) -> SwitchType {
        SwitchType(rawValue: code) ?? .unknown
    }
}
