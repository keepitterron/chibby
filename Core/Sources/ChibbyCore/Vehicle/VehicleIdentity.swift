// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A parsed vehicle: its six attributes and what the cluster can do.
public struct VehicleIdentity: Hashable, Sendable {
    public let information: VehicleInformation
    public let capabilities: VehicleCapabilities

    public init(information: VehicleInformation, capabilities: VehicleCapabilities) {
        self.information = information
        self.capabilities = capabilities
    }

    /// `Honda <series>`, or `Honda Motorcycle` when the bike reported no series code.
    public var defaultName: String { VehicleIdentity.defaultName(seriesCode: information.seriesCode) }

    public static func defaultName(seriesCode: String) -> String {
        let trimmed = seriesCode.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Honda Motorcycle" : "Honda \(trimmed)"
    }

    /// Parses the raw bytes read from the six Vehicle Information characteristics. Any of them may
    /// be `nil` (not read): a missing single-byte value reads as 0 (and so a missing destination as
    /// the default market, a missing switch type as `reserved`), a missing series code as empty and
    /// a missing display capability as declaring nothing.
    ///
    /// - Parameter segmentDisplay: whether the rider declared a segment display cluster.
    public static func parse(
        vehicleType: Data?,
        displayCapability: Data?,
        switchType: Data?,
        categoryId: Data?,
        seriesCode: Data?,
        destinationId: Data?,
        segmentDisplay: Bool = false
    ) -> VehicleIdentity {
        let information = VehicleInformation(
            vehicleType: VehicleInfoParsers.parseSingleByte(vehicleType),
            displayCapability: displayCapability.map { [UInt8]($0) } ?? [],
            switchType: SwitchType.fromCode(VehicleInfoParsers.parseSingleByte(switchType)),
            categoryId: VehicleInfoParsers.parseSingleByte(categoryId),
            seriesCode: VehicleInfoParsers.parseSeriesCode(seriesCode),
            destinationId: DestinationId.fromCode(VehicleInfoParsers.parseSingleByte(destinationId)))
        return VehicleIdentity(
            information: information,
            capabilities: .from(information, segmentDisplay: segmentDisplay))
    }
}
