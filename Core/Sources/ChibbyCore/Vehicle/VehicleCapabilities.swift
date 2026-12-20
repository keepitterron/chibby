// SPDX-License-Identifier: GPL-3.0-or-later

/// The layers the link declares it accepts, one bit each in the first byte of DisplayCapability.
public struct DisplayCapability: OptionSet, Hashable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let indicator = DisplayCapability(rawValue: 0x01)
    public static let popUpDisplay = DisplayCapability(rawValue: 0x02)
    public static let mysteryBox = DisplayCapability(rawValue: 0x04)
}

/// What the connected cluster can do, from the DisplayCapability bitmask and whether the rider
/// declared a segment display.
public struct VehicleCapabilities: Hashable, Sendable {
    /// Whether the cluster is a segment display rather than a colour panel. Recorded as given;
    /// nothing else in this type changes with it except ``supportsColor``.
    public let segmentDisplay: Bool
    /// The layers the link declares.
    public let declaredCapabilities: DisplayCapability

    public init(segmentDisplay: Bool = false, declaredCapabilities: DisplayCapability = []) {
        self.segmentDisplay = segmentDisplay
        self.declaredCapabilities = declaredCapabilities
    }

    /// A segment display has no palette to address.
    public var supportsColor: Bool { !segmentDisplay }

    /// The link declares pop-up display support.
    public var supportsModals: Bool { declaredCapabilities.contains(.popUpDisplay) }

    /// Colour panel with every layer, for use before any bike has identified itself.
    public static let permissive = VehicleCapabilities(
        segmentDisplay: false,
        declaredCapabilities: [.indicator, .popUpDisplay, .mysteryBox])

    /// Decodes the first byte of DisplayCapability. Further bytes and unknown bits are ignored;
    /// an empty payload declares nothing.
    public static func declaredFrom(_ displayCapability: [UInt8]) -> DisplayCapability {
        guard let mask = displayCapability.first else { return [] }
        return DisplayCapability(rawValue: mask).intersection([.indicator, .popUpDisplay, .mysteryBox])
    }

    /// Capabilities for an identified vehicle.
    public static func from(_ information: VehicleInformation, segmentDisplay: Bool = false) -> VehicleCapabilities {
        VehicleCapabilities(
            segmentDisplay: segmentDisplay,
            declaredCapabilities: declaredFrom(information.displayCapability))
    }
}
