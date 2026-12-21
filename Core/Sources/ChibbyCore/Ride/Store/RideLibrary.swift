// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// What the recorder and the screens ask of the store.
public enum RideCommand: Equatable, Sendable {

    public struct Open: Equatable, Sendable {
        public let segmentId: String
        public let sessionId: Int64?
        public let vehicleId: String?
        public let vehicleName: String?
        public let startMillis: Int64
        public let mergeWindowMillis: Int64

        public init(
            segmentId: String,
            sessionId: Int64? = nil,
            vehicleId: String?,
            vehicleName: String?,
            startMillis: Int64,
            mergeWindowMillis: Int64
        ) {
            self.segmentId = segmentId
            self.sessionId = sessionId
            self.vehicleId = vehicleId
            self.vehicleName = vehicleName
            self.startMillis = startMillis
            self.mergeWindowMillis = mergeWindowMillis
        }
    }

    /// A session started: a segment exists from now, though it joins a ride only with its first fix.
    case open(Open)
    case append(segmentId: String, fixes: [Fix], events: [RideEvent])
    case close(segmentId: String, kind: CloseKind, reason: String?, endMillis: Int64)

    /// The rider's "join with the previous ride": its segments move into the ride that started
    /// before it.
    case joinWithPrevious(rideId: String)

    /// The rider's "split this segment off": it becomes a ride of its own.
    case splitSegment(rideId: String, segmentId: String)

    /// A `nil` or blank title removes it.
    case rename(rideId: String, title: String?)
    case setNotes(rideId: String, notes: String)
    case setFavorite(rideId: String, favorite: Bool)

    /// Deleting is deleting: no bin. The screen confirms before it asks.
    case delete(rideId: String)
    case deleteAll
    case applyRetention(RideRetention, nowMillis: Int64)
}

public struct LoadedSegment: Equatable, Sendable {

    /// `nil` while the segment is still being recorded.
    public let document: SegmentDocument?
    public let fixes: [Fix]
    public let events: [RideEvent]

    /// `false` when the track is in a format this version cannot read; its files are kept untouched.
    public let readable: Bool

    public init(document: SegmentDocument?, fixes: [Fix], events: [RideEvent], readable: Bool = true) {
        self.document = document
        self.fixes = fixes
        self.events = events
        self.readable = readable
    }
}

/// A ride with its tracks, one per segment.
public struct LoadedRide: Equatable, Sendable {
    public let document: RideDocument
    public let segments: [LoadedSegment]

    public init(document: RideDocument, segments: [LoadedSegment]) {
        self.document = document
        self.segments = segments
    }
}

/// What the screens see of the ride store: the rides, a ride's tracks, and the edit queue.
public protocol RideLibrary: RideCommandSink {

    /// Every ride on disk, newest first; empty until the store has read its directory.
    var rides: [RideDocument] { get }

    /// The rides now, then every change to them.
    func rideUpdates() -> AsyncStream<[RideDocument]>

    /// Each time a segment closes with fixes from now on, its ride as it then stands.
    func savedRides() -> AsyncStream<RideDocument>

    /// The ride with its tracks as of every command submitted so far; `nil` when there is no such ride.
    func load(_ rideId: String) async -> LoadedRide?

    /// Waits until every command submitted so far has been applied.
    func flush() async
}
