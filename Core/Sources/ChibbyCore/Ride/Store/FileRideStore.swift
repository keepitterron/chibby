// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// **Sole owner of the ride directory**: the only class that creates, appends to, closes, recovers,
/// edits or deletes anything under its root. Everything goes through one serial queue that outlives
/// the session: a segment is closed here after the recording that filled it is gone.
///
/// ```
/// <root>/<rideId>/ride.json
/// <root>/<rideId>/<segmentId>/track.bin | events.ndjson | segment.json
/// ```
///
/// An app holds one store per directory for its whole life. A new store first closes what the death
/// of the process left open, so everything recorded up to the last batch survives it.
public final class FileRideStore: RideLibrary, @unchecked Sendable {

    /// A segment without a fix for this long picks its ride by time alone.
    static let decideWithoutFix: Duration = .seconds(120)

    private static let rideFile = "ride.json"
    private static let trackFile = "track.bin"
    private static let eventsFile = "events.ndjson"
    private static let segmentFile = "segment.json"

    private final class OpenSegment {
        let open: RideCommand.Open

        /// `nil` until the segment joins or begins a ride.
        var rideId: String?
        var pendingEvents: [RideEvent] = []
        var fixCount = 0
        var lastFix: Fix?
        var decisionTimer: ClockTimer?

        init(_ open: RideCommand.Open) {
            self.open = open
        }
    }

    private let root: URL
    private let clock: any SessionClock
    private let newId: @Sendable () -> String
    private let onFailure: (@Sendable (String, Error) -> Void)?
    private let files = FileManager()
    private let queue = DispatchQueue(label: "chibby.ride-store", qos: .utility)
    private let list = ObservableValue<[RideDocument]>([])
    private let saved = EventBroadcaster<RideDocument>(bufferingPolicy: .bufferingNewest(16))

    // Touched on the queue only.
    private var openSegments: [String: OpenSegment] = [:]
    private var closedSegments: Set<String> = []

    /// - Parameters:
    ///   - root: the ride directory; created with the first ride.
    ///   - clock: the monotonic clock, for the wait of a segment without a fix.
    ///   - newId: names each ride; it becomes a directory name.
    ///   - onFailure: told what failed and why, on the store's queue. A failure never stops the
    ///     commands behind it.
    public init(
        root: URL,
        clock: any SessionClock = SystemClock(),
        newId: @escaping @Sendable () -> String = { UUID().uuidString },
        onFailure: (@Sendable (String, Error) -> Void)? = nil
    ) {
        self.root = root
        self.clock = clock
        self.newId = newId
        self.onFailure = onFailure
        queue.async { [self] in
            recover()
            upgradeSummaries()
            refreshList()
        }
    }

    // MARK: RideLibrary

    public var rides: [RideDocument] { list.value }

    public func rideUpdates() -> AsyncStream<[RideDocument]> { list.updates() }

    public func savedRides() -> AsyncStream<RideDocument> { saved.subscribe() }

    public func submit(_ command: RideCommand) {
        queue.async { [self] in
            guarded("command") { try execute(command) }
        }
    }

    public func load(_ rideId: String) async -> LoadedRide? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                continuation.resume(returning: guarded("load") { try readRide(rideId) } ?? nil)
            }
        }
    }

    public func flush() async {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume() }
        }
    }

    // MARK: Commands. Everything below runs on the queue.

    private func execute(_ command: RideCommand) throws {
        switch command {
        case .open(let open):
            self.open(open)
        case .append(let segmentId, let fixes, let events):
            try append(segmentId, fixes, events)
        case .close(let segmentId, let kind, let reason, let endMillis):
            try close(segmentId, kind, reason, endMillis)
        case .joinWithPrevious(let rideId):
            try joinWithPrevious(rideId)
        case .splitSegment(let rideId, let segmentId):
            try split(rideId, segmentId)
        case .rename(let rideId, let title):
            try edit(rideId) { $0.title = title.flatMap { $0.isBlank ? nil : $0 } }
        case .setNotes(let rideId, let notes):
            try edit(rideId) { $0.notes = notes }
        case .setFavorite(let rideId, let favorite):
            try edit(rideId) { $0.favorite = favorite }
        case .delete(let rideId):
            try delete(rideId)
        case .deleteAll:
            for rideId in directories(in: root) { guarded("delete") { try delete(rideId) } }
            refreshList()
        case .applyRetention(let retention, let nowMillis):
            applyRetention(retention, nowMillis)
        }
    }

    /// A segment opened twice is ignored the second time.
    private func open(_ open: RideCommand.Open) {
        let segmentId = open.segmentId
        guard openSegments[segmentId] == nil, !closedSegments.contains(segmentId) else { return }
        let segment = OpenSegment(open)
        openSegments[segmentId] = segment
        segment.decisionTimer = clock.schedule(at: clock.now.advanced(by: Self.decideWithoutFix)) { [weak self] in
            guard let self else { return }
            self.queue.async {
                guard let segment = self.openSegments[segmentId], segment.rideId == nil else { return }
                self.guarded("decide") { try self.decide(segment, firstFix: nil) }
            }
        }
    }

    /// New ride or the previous one: with the first fix, or by time alone after ``decideWithoutFix``.
    private func decide(_ segment: OpenSegment, firstFix: LatLon?) throws {
        segment.decisionTimer?.cancel()
        let previous = previousSegment()
        let joins = MergeRule.joins(
            previous: previous,
            vehicleId: segment.open.vehicleId,
            startMillis: segment.open.startMillis,
            mergeWindowMillis: segment.open.mergeWindowMillis,
            firstFix: firstFix
        )
        if joins, let previous {
            try attach(segment, to: readDocument(previous.rideId) ?? RideDocument(id: previous.rideId))
        } else {
            try attach(segment, to: RideDocument(
                id: newId(),
                vehicleId: segment.open.vehicleId,
                vehicleName: segment.open.vehicleName
            ))
        }
    }

    /// The closed segment that ended last, whichever ride it is in.
    private func previousSegment() -> PreviousSegment? {
        directories(in: root).compactMap(readDocument).flatMap { ride in
            ride.segmentIds.compactMap { segmentId in
                readSegment(ride.id, segmentId).map { segment in
                    PreviousSegment(
                        rideId: ride.id,
                        vehicleId: ride.vehicleId,
                        endMillis: segment.endMillis,
                        endPosition: segment.endPosition
                    )
                }
            }
        }.max { $0.endMillis < $1.endMillis }
    }

    private func attach(_ segment: OpenSegment, to ride: RideDocument) throws {
        segment.rideId = ride.id
        let directory = segmentDirectory(ride.id, segment.open.segmentId)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        try TrackCodec.header(createdMillis: segment.open.startMillis)
            .write(to: directory.appendingPathComponent(Self.trackFile))
        var ride = ride
        ride.segmentIds.append(segment.open.segmentId)
        try writeDocument(ride)
        try appendEvents(segment.pendingEvents, in: directory)
        segment.pendingEvents = []
    }

    /// Fixes for a segment that is not open are dropped.
    private func append(_ segmentId: String, _ fixes: [Fix], _ events: [RideEvent]) throws {
        guard let segment = openSegments[segmentId] else { return }
        if segment.rideId == nil {
            guard let first = fixes.first else {
                segment.pendingEvents += events
                return
            }
            try decide(segment, firstFix: first.position)
        }
        guard let rideId = segment.rideId else { return }
        let directory = segmentDirectory(rideId, segmentId)
        if let last = fixes.last {
            var records = Data(capacity: fixes.count * TrackCodec.recordSize)
            for fix in fixes { records.append(TrackCodec.encode(fix)) }
            try append(records, to: directory.appendingPathComponent(Self.trackFile))
            segment.fixCount += fixes.count
            segment.lastFix = last
        }
        try appendEvents(events, in: directory)
    }

    /// A segment that closes without a fix leaves nothing.
    private func close(_ segmentId: String, _ kind: CloseKind, _ reason: String?, _ endMillis: Int64) throws {
        guard let segment = openSegments.removeValue(forKey: segmentId) else { return }
        segment.decisionTimer?.cancel()
        closedSegments.insert(segmentId)
        guard let rideId = segment.rideId else { return }
        if segment.fixCount == 0 {
            try dropSegment(rideId, segmentId)
            return
        }
        try writeSegment(SegmentDocument(
            id: segmentId,
            sessionId: segment.open.sessionId,
            startMillis: segment.open.startMillis,
            endMillis: endMillis,
            closeKind: kind,
            closeReason: reason,
            fixCount: segment.fixCount,
            endLatitude: segment.lastFix?.latitude,
            endLongitude: segment.lastFix?.longitude
        ), in: rideId)
        try recompute(rideId)
        if let ride = readDocument(rideId) { saved.emit(ride) }
    }

    private func edit(_ rideId: String, _ change: (inout RideDocument) -> Void) throws {
        guard var ride = readDocument(rideId) else { return }
        change(&ride)
        try writeDocument(ride)
        refreshList()
    }

    /// What the rider saw goes at once. A segment still recording in it moves to a ride of its own
    /// first and keeps recording there: deleting never silently does nothing.
    private func delete(_ rideId: String) throws {
        defer { refreshList() }
        try detachRecording(from: rideId)
        try remove(rideDirectory(rideId))
    }

    /// Moves the segments still recording in the ride to a new one, which their close summarises.
    private func detachRecording(from rideId: String) throws {
        let recording = openSegments.values.filter { $0.rideId == rideId }.map(\.open.segmentId).sorted()
        if recording.isEmpty { return }
        let ride = readDocument(rideId)
        let newRide = RideDocument(
            id: newId(),
            vehicleId: ride?.vehicleId,
            vehicleName: ride?.vehicleName,
            segmentIds: recording
        )
        try files.createDirectory(at: rideDirectory(newRide.id), withIntermediateDirectories: true)
        for segmentId in recording { try moveSegment(segmentId, from: rideId, to: newRide.id) }
        try writeDocument(newRide)
    }

    /// Moves a segment's directory, and if it is still recording, where its next fixes go.
    private func moveSegment(_ segmentId: String, from: String, to: String) throws {
        try files.moveItem(at: segmentDirectory(from, segmentId), to: segmentDirectory(to, segmentId))
        if let segment = openSegments[segmentId], segment.rideId == from { segment.rideId = to }
    }

    private func applyRetention(_ retention: RideRetention, _ nowMillis: Int64) {
        guard let days = retention.days else { return }
        let cutoff = nowMillis - days * 86_400_000
        let recording = Set(openSegments.values.compactMap(\.rideId))
        for ride in list.value where !ride.favorite && !recording.contains(ride.id) {
            guard let summary = ride.summary, summary.endMillis < cutoff else { continue }
            guarded("retention") { try remove(rideDirectory(ride.id)) }
        }
        refreshList()
    }

    private func joinWithPrevious(_ rideId: String) throws {
        guard let ride = readDocument(rideId), let start = ride.summary?.startMillis else { return }
        let earlier = list.value.compactMap { other -> (id: String, start: Int64)? in
            guard other.id != rideId, let otherStart = other.summary?.startMillis, otherStart < start else { return nil }
            return (other.id, otherStart)
        }
        // Read from disk, not the list: a segment attached since the list was last refreshed counts.
        guard let previousId = earlier.max(by: { $0.start < $1.start })?.id,
              var previous = readDocument(previousId) else { return }
        for segmentId in ride.segmentIds { try moveSegment(segmentId, from: rideId, to: previousId) }
        previous.segmentIds = (previous.segmentIds + ride.segmentIds)
            .map { (id: $0, start: segmentStart(previousId, $0)) }
            .sorted { $0.start < $1.start }
            .map(\.id)
        try writeDocument(previous)
        try remove(rideDirectory(rideId))
        try recompute(previousId)
    }

    private func segmentStart(_ rideId: String, _ segmentId: String) -> Int64 {
        openSegments[segmentId]?.open.startMillis ?? readSegment(rideId, segmentId)?.startMillis ?? .max
    }

    private func split(_ rideId: String, _ segmentId: String) throws {
        guard var ride = readDocument(rideId), ride.segmentIds.contains(segmentId),
              ride.segmentIds.count >= 2 else { return }
        let newRide = RideDocument(
            id: newId(),
            vehicleId: ride.vehicleId,
            vehicleName: ride.vehicleName,
            segmentIds: [segmentId]
        )
        try files.createDirectory(at: rideDirectory(newRide.id), withIntermediateDirectories: true)
        try moveSegment(segmentId, from: rideId, to: newRide.id)
        try writeDocument(newRide)
        ride.segmentIds.removeAll { $0 == segmentId }
        try writeDocument(ride)
        try recompute(newRide.id)
        try recompute(rideId)
    }

    private func dropSegment(_ rideId: String, _ segmentId: String) throws {
        try remove(segmentDirectory(rideId, segmentId))
        guard var ride = readDocument(rideId) else { return }
        ride.segmentIds.removeAll { $0 == segmentId }
        if ride.segmentIds.isEmpty {
            try remove(rideDirectory(rideId))
            refreshList()
        } else {
            try writeDocument(ride)
            try recompute(rideId)
        }
    }

    // MARK: Start

    /// A segment with a track and no `segment.json` was cut by the death of the process: its last,
    /// half-written record is cut off and it closes as ``CloseKind/truncated`` at its last fix. Runs
    /// before any command, so before any new segment opens. One ride that cannot be recovered never
    /// stops the recovery of the others.
    private func recover() {
        for rideId in directories(in: root) {
            guarded("recovery of \(rideId)") { try recoverRide(rideId) }
        }
    }

    private func recoverRide(_ rideId: String) throws {
        guard var ride = readDocument(rideId) else { return }
        var changed = false
        for segmentId in ride.segmentIds {
            let directory = segmentDirectory(rideId, segmentId)
            if exists(directory.appendingPathComponent(Self.segmentFile)) { continue }
            let track: Track?
            do {
                track = try repairedTrack(directory.appendingPathComponent(Self.trackFile))
            } catch TrackError.unsupportedVersion {
                ride.unsupported = true
                try writeDocument(ride)
                continue
            } catch is TrackError {
                // Died before the header was whole: there is nothing in it to keep.
                track = nil
            }
            changed = true
            guard let track, let last = track.fixes.last else {
                try remove(directory)
                continue
            }
            try writeSegment(SegmentDocument(
                id: segmentId,
                startMillis: track.createdMillis,
                endMillis: last.timeMillis,
                closeKind: .truncated,
                fixCount: track.fixes.count,
                endLatitude: last.latitude,
                endLongitude: last.longitude
            ), in: rideId)
        }
        guard changed else { return }
        ride.segmentIds.removeAll { !exists(segmentDirectory(rideId, $0)) }
        if ride.segmentIds.isEmpty {
            try remove(rideDirectory(rideId))
        } else {
            try writeDocument(ride)
            try recompute(rideId)
        }
    }

    /// The track after cutting off a record that was not written whole; `nil` when there is none.
    private func repairedTrack(_ file: URL) throws -> Track? {
        guard exists(file) else { return nil }
        let bytes = try Data(contentsOf: file)
        let complete = TrackCodec.completeLength(bytes.count)
        if complete < bytes.count {
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.truncate(atOffset: UInt64(complete))
        }
        return try TrackCodec.decode(bytes)
    }

    /// A summary written by an older summarizer is rebuilt from the track, which never changes. So is
    /// one that never got written because the process died between closing a segment and summarising.
    private func upgradeSummaries() {
        for ride in directories(in: root).compactMap(readDocument) {
            let stale = ride.summary.map { $0.summaryVersion < RideSummarizer.version }
                ?? ride.segmentIds.contains { readSegment(ride.id, $0) != nil }
            if stale { guarded("upgrade of \(ride.id)") { try recompute(ride.id) } }
        }
    }

    // MARK: Files

    /// Rebuilds the summary from the closed segments.
    private func recompute(_ rideId: String) throws {
        guard let loaded = try readRide(rideId) else { return }
        let closed = loaded.segments.filter { $0.document != nil }
        var ride = loaded.document
        ride.summary = RideSummarizer.summarize(closed.map(\.fixes), events: closed.flatMap(\.events))
        ride.unsupported = loaded.segments.contains { !$0.readable }
        try writeDocument(ride)
        refreshList()
    }

    private func readRide(_ rideId: String) throws -> LoadedRide? {
        guard let ride = readDocument(rideId) else { return nil }
        let segments = try ride.segmentIds.map { segmentId -> LoadedSegment in
            let directory = segmentDirectory(rideId, segmentId)
            let trackFile = directory.appendingPathComponent(Self.trackFile)
            let eventsFile = directory.appendingPathComponent(Self.eventsFile)
            var fixes: [Fix] = []
            var readable = true
            if exists(trackFile) {
                do {
                    fixes = try TrackCodec.decode(Data(contentsOf: trackFile)).fixes
                } catch is TrackError {
                    readable = false
                }
            }
            let events = exists(eventsFile) ? RideEventCodec.decodeLines(try text(of: eventsFile)).events : []
            return LoadedSegment(
                document: readSegment(rideId, segmentId),
                fixes: fixes,
                events: events,
                readable: readable
            )
        }
        return LoadedRide(document: ride, segments: segments)
    }

    private func refreshList() {
        list.value = directories(in: root).compactMap(readDocument).sorted {
            ($0.summary?.startMillis ?? .min) > ($1.summary?.startMillis ?? .min)
        }
    }

    /// `nil` for a missing or unreadable file: one bad ride never stops the list, the merge or a new
    /// ride.
    private func readDocument(_ rideId: String) -> RideDocument? {
        let file = rideDirectory(rideId).appendingPathComponent(Self.rideFile)
        guard exists(file) else { return nil }
        return guarded("reading \(rideId)/\(Self.rideFile)") { try RideJson.decodeRide(text(of: file)) }
    }

    private func readSegment(_ rideId: String, _ segmentId: String) -> SegmentDocument? {
        let file = segmentDirectory(rideId, segmentId).appendingPathComponent(Self.segmentFile)
        guard exists(file) else { return nil }
        return guarded("reading \(rideId)/\(segmentId)/\(Self.segmentFile)") {
            try RideJson.decodeSegment(text(of: file))
        }
    }

    private func writeDocument(_ ride: RideDocument) throws {
        let file = rideDirectory(ride.id).appendingPathComponent(Self.rideFile)
        try writeAtomically(RideJson.encodeRide(ride), to: file)
    }

    private func writeSegment(_ segment: SegmentDocument, in rideId: String) throws {
        let file = segmentDirectory(rideId, segment.id).appendingPathComponent(Self.segmentFile)
        try writeAtomically(RideJson.encodeSegment(segment), to: file)
    }

    /// Synced before the rename, so a power cut leaves the old file or the new one, never an empty one.
    private func writeAtomically(_ text: String, to file: URL) throws {
        let temporary = file.appendingPathExtension("tmp")
        try Data().write(to: temporary)
        let handle = try FileHandle(forWritingTo: temporary)
        do {
            defer { try? handle.close() }
            try handle.write(contentsOf: Data(text.utf8))
            try handle.synchronize()
        }
        guard rename(temporary.path, file.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private func appendEvents(_ events: [RideEvent], in directory: URL) throws {
        if events.isEmpty { return }
        let lines = try events.map { try RideEventCodec.encodeLine($0) + "\n" }.joined()
        try append(Data(lines.utf8), to: directory.appendingPathComponent(Self.eventsFile))
    }

    private func append(_ data: Data, to file: URL) throws {
        if !exists(file) {
            try data.write(to: file)
            return
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    private func text(of file: URL) throws -> String {
        String(decoding: try Data(contentsOf: file), as: UTF8.self)
    }

    private func rideDirectory(_ rideId: String) -> URL {
        root.appendingPathComponent(rideId, isDirectory: true)
    }

    private func segmentDirectory(_ rideId: String, _ segmentId: String) -> URL {
        rideDirectory(rideId).appendingPathComponent(segmentId, isDirectory: true)
    }

    private func exists(_ url: URL) -> Bool { files.fileExists(atPath: url.path) }

    private func remove(_ url: URL) throws {
        if exists(url) { try files.removeItem(at: url) }
    }

    /// The names of the directories in `parent`, sorted; none when it does not exist.
    private func directories(in parent: URL) -> [String] {
        let names = (try? files.contentsOfDirectory(atPath: parent.path)) ?? []
        return names.filter { name in
            var isDirectory: ObjCBool = false
            let path = parent.appendingPathComponent(name).path
            return files.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
        }.sorted()
    }

    /// One failing item never stops the queue: it is reported and the next one runs.
    @discardableResult
    private func guarded<T>(_ what: String, _ body: () throws -> T) -> T? {
        do {
            return try body()
        } catch {
            onFailure?(what, error)
            return nil
        }
    }
}
