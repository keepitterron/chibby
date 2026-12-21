// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The last closed segment on the phone, which a new one may continue.
public struct PreviousSegment: Equatable, Sendable {
    public let rideId: String
    public let vehicleId: String?
    public let endMillis: Int64
    public let endPosition: LatLon?

    public init(rideId: String, vehicleId: String?, endMillis: Int64, endPosition: LatLon?) {
        self.rideId = rideId
        self.vehicleId = vehicleId
        self.endMillis = endMillis
        self.endPosition = endPosition
    }
}

/// A new segment continues the previous ride when it starts within the merge window after it ended,
/// on the same motorcycle, and its first fix is within ``maxDistanceMeters`` of where it ended. With
/// no fix yet, time alone decides. A fuel stop or a dropped link does not split a ride in two.
public enum MergeRule {

    public static let maxDistanceMeters = 1_000.0

    public static func joins(
        previous: PreviousSegment?,
        vehicleId: String?,
        startMillis: Int64,
        mergeWindowMillis: Int64,
        firstFix: LatLon?
    ) -> Bool {
        guard let previous, mergeWindowMillis > 0 else { return false }
        if previous.vehicleId != vehicleId { return false }
        if startMillis - previous.endMillis > mergeWindowMillis { return false }
        if let firstFix, let end = previous.endPosition,
           GeoMath.haversineMeters(end, firstFix) > maxDistanceMeters { return false }
        return true
    }
}
