// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// How a segment ended. Its raw values are the stored spelling.
public enum CloseKind: String, Codable, Sendable {

    /// The session closed; ``SegmentDocument/closeReason`` says why.
    case sessionClosed = "SESSION_CLOSED"
    case lowBattery = "LOW_BATTERY"

    /// The process died with the segment open; closed on recovery at its last fix.
    case truncated = "TRUNCATED"

    /// Not one valid fix: the segment is deleted and never shown.
    case noFix = "NO_FIX"
}

/// `segment.json`: written once, when the segment closes. Its absence is what marks a truncated
/// segment.
public struct SegmentDocument: Equatable, Hashable, Sendable {
    public var id: String
    public var sessionId: Int64?
    public var startMillis: Int64
    public var endMillis: Int64
    public var closeKind: CloseKind
    public var closeReason: String?
    public var fixCount: Int
    public var endLatitude: Double?
    public var endLongitude: Double?

    public init(
        id: String,
        sessionId: Int64? = nil,
        startMillis: Int64,
        endMillis: Int64,
        closeKind: CloseKind,
        closeReason: String? = nil,
        fixCount: Int = 0,
        endLatitude: Double? = nil,
        endLongitude: Double? = nil
    ) {
        self.id = id
        self.sessionId = sessionId
        self.startMillis = startMillis
        self.endMillis = endMillis
        self.closeKind = closeKind
        self.closeReason = closeReason
        self.fixCount = fixCount
        self.endLatitude = endLatitude
        self.endLongitude = endLongitude
    }

    var endPosition: LatLon? {
        guard let endLatitude, let endLongitude else { return nil }
        return LatLon(latitude: endLatitude, longitude: endLongitude)
    }
}

extension SegmentDocument: Codable {

    private enum CodingKeys: String, CodingKey {
        case id, sessionId, startMillis, endMillis, closeKind, closeReason, fixCount
        case endLatitude, endLongitude
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            sessionId: try container.decodeIfPresent(Int64.self, forKey: .sessionId),
            startMillis: try container.decode(Int64.self, forKey: .startMillis),
            endMillis: try container.decode(Int64.self, forKey: .endMillis),
            closeKind: try container.decode(CloseKind.self, forKey: .closeKind),
            closeReason: try container.decodeIfPresent(String.self, forKey: .closeReason),
            fixCount: try container.decodeIfPresent(Int.self, forKey: .fixCount) ?? 0,
            endLatitude: try container.decodeIfPresent(Double.self, forKey: .endLatitude),
            endLongitude: try container.decodeIfPresent(Double.self, forKey: .endLongitude)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(sessionId, forKey: .sessionId)
        try container.encode(startMillis, forKey: .startMillis)
        try container.encode(endMillis, forKey: .endMillis)
        try container.encode(closeKind, forKey: .closeKind)
        try container.encodeIfPresent(closeReason, forKey: .closeReason)
        if fixCount != 0 { try container.encode(fixCount, forKey: .fixCount) }
        try container.encodeIfPresent(endLatitude, forKey: .endLatitude)
        try container.encodeIfPresent(endLongitude, forKey: .endLongitude)
    }
}

/// `ride.json`: what the rider edits plus the derived summary.
///
/// Every field but the id has a default: a missing one reads as it, and one that holds it is not
/// written.
public struct RideDocument: Equatable, Hashable, Identifiable, Sendable {
    public var id: String

    /// `nil` until the rider names the ride.
    public var title: String?
    public var notes: String
    public var favorite: Bool

    /// Identifies the motorcycle; stored as `vehicleAddress`.
    public var vehicleId: String?
    public var vehicleName: String?
    public var segmentIds: [String]

    /// `nil` while the first segment of the ride is still being recorded.
    public var summary: RideSummary?

    /// `true` when a segment of this ride could not be read; the ride stays, shown as unsupported.
    public var unsupported: Bool

    public init(
        id: String,
        title: String? = nil,
        notes: String = "",
        favorite: Bool = false,
        vehicleId: String? = nil,
        vehicleName: String? = nil,
        segmentIds: [String] = [],
        summary: RideSummary? = nil,
        unsupported: Bool = false
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.favorite = favorite
        self.vehicleId = vehicleId
        self.vehicleName = vehicleName
        self.segmentIds = segmentIds
        self.summary = summary
        self.unsupported = unsupported
    }
}

extension RideDocument: Codable {

    private enum CodingKeys: String, CodingKey {
        case id, title, notes, favorite
        case vehicleId = "vehicleAddress"
        case vehicleName, segmentIds, summary, unsupported
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            title: try container.decodeIfPresent(String.self, forKey: .title),
            notes: try container.decodeIfPresent(String.self, forKey: .notes) ?? "",
            favorite: try container.decodeIfPresent(Bool.self, forKey: .favorite) ?? false,
            vehicleId: try container.decodeIfPresent(String.self, forKey: .vehicleId),
            vehicleName: try container.decodeIfPresent(String.self, forKey: .vehicleName),
            segmentIds: try container.decodeIfPresent([String].self, forKey: .segmentIds) ?? [],
            summary: try container.decodeIfPresent(RideSummary.self, forKey: .summary),
            unsupported: try container.decodeIfPresent(Bool.self, forKey: .unsupported) ?? false
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(title, forKey: .title)
        if !notes.isEmpty { try container.encode(notes, forKey: .notes) }
        if favorite { try container.encode(favorite, forKey: .favorite) }
        try container.encodeIfPresent(vehicleId, forKey: .vehicleId)
        try container.encodeIfPresent(vehicleName, forKey: .vehicleName)
        if !segmentIds.isEmpty { try container.encode(segmentIds, forKey: .segmentIds) }
        try container.encodeIfPresent(summary, forKey: .summary)
        if unsupported { try container.encode(unsupported, forKey: .unsupported) }
    }
}

/// The JSON of the ride directory: one line, sorted keys, unknown keys ignored.
public enum RideJson {

    public static func encodeRide(_ document: RideDocument) throws -> String { try encode(document) }

    public static func decodeRide(_ text: String) throws -> RideDocument { try decode(text) }

    public static func encodeSegment(_ document: SegmentDocument) throws -> String { try encode(document) }

    public static func decodeSegment(_ text: String) throws -> SegmentDocument { try decode(text) }

    static func encode<Value: Encodable>(_ value: Value) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    static func decode<Value: Decodable>(_ text: String) throws -> Value {
        try JSONDecoder().decode(Value.self, from: Data(text.utf8))
    }
}
