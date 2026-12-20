// SPDX-License-Identifier: GPL-3.0-or-later

/// The six vehicle identity attributes read from the Vehicle Information service.
public struct VehicleInformation: Hashable, Sendable {
    public let vehicleType: Int
    /// The raw DisplayCapability bytes; see ``VehicleCapabilities/declaredFrom(_:)``.
    public let displayCapability: [UInt8]
    public let switchType: SwitchType
    public let categoryId: Int
    /// Four upper-case hex digits, or empty when the bike reported none.
    public let seriesCode: String
    public let destinationId: DestinationId

    public init(
        vehicleType: Int,
        displayCapability: [UInt8],
        switchType: SwitchType,
        categoryId: Int,
        seriesCode: String,
        destinationId: DestinationId
    ) {
        self.vehicleType = vehicleType
        self.displayCapability = displayCapability
        self.switchType = switchType
        self.categoryId = categoryId
        self.seriesCode = seriesCode
        self.destinationId = destinationId
    }
}
