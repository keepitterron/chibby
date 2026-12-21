// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

/// 2026-06-14T09:30:00Z, the instant of the golden track record.
let rideT0: Int64 = 1_781_429_400_000

let rideOrigin = LatLon(latitude: 42.5, longitude: -8.8)

/// The point `north` and `east` metres away from `origin` along one great circle.
func offset(_ origin: LatLon, north: Double = 0, east: Double = 0) -> LatLon {
    let distance = hypot(north, east) / GeoMath.earthRadiusMeters
    let bearing = atan2(east, north)
    let phi1 = GeoMath.radians(origin.latitude)
    let lambda1 = GeoMath.radians(origin.longitude)
    let phi2 = asin(sin(phi1) * cos(distance) + cos(phi1) * sin(distance) * cos(bearing))
    let lambda2 = lambda1 + atan2(sin(bearing) * sin(distance) * cos(phi1), cos(distance) - sin(phi1) * sin(phi2))
    return LatLon(latitude: GeoMath.degrees(phi2), longitude: GeoMath.degrees(lambda2))
}

func east(_ origin: LatLon, _ meters: Double) -> LatLon { offset(origin, east: meters) }

func fixAt(
    _ seconds: Int,
    _ position: LatLon,
    accuracy: Double? = 5,
    speed: Double? = nil,
    bearing: Double? = nil,
    altitude: Double? = nil,
    pressure: Double? = nil,
    msl: Bool = true,
    verticalAccuracy: Double? = nil
) -> Fix {
    Fix(
        timeMillis: rideT0 + Int64(seconds) * 1_000,
        latitude: position.latitude,
        longitude: position.longitude,
        altitudeMeters: altitude,
        altitudeIsMsl: altitude != nil && msl,
        speedMps: speed,
        bearingDegrees: bearing,
        horizontalAccuracyMeters: accuracy,
        verticalAccuracyMeters: verticalAccuracy,
        pressureHpa: pressure
    )
}

/// `count` fixes a second apart, riding east at 10 m/s.
func ridingFixes(_ count: Int, fromSecond: Int = 0, from start: LatLon = rideOrigin) -> [Fix] {
    (0..<count).map { fixAt(fromSecond + $0, east(start, Double($0) * 10), speed: 10) }
}

/// The reference ride: four corners one minute apart.
let referenceRide: [Fix] = [
    fixAt(0, LatLon(latitude: 42.5, longitude: -8.8)),
    fixAt(60, LatLon(latitude: 42.5, longitude: -8.79)),
    fixAt(120, LatLon(latitude: 42.509, longitude: -8.79)),
    fixAt(180, LatLon(latitude: 42.509, longitude: -8.8)),
]

extension Fix {
    func with(_ change: (inout Fix) -> Void) -> Fix {
        var copy = self
        change(&copy)
        return copy
    }
}

/// The fix whose record is written out byte by byte in the codec tests.
let goldenFix = Fix(
    timeMillis: rideT0,
    latitude: 42.5,
    longitude: -8.8,
    altitudeMeters: 12.34,
    altitudeIsMsl: true,
    speedMps: 13.89,
    bearingDegrees: 90.5,
    horizontalAccuracyMeters: 4.2,
    satellites: 9,
    pressureHpa: 1_013.2
)

/// A fix with nothing but a time and a position, a minute after ``goldenFix``.
let bareFix = Fix(timeMillis: rideT0 + 60_000, latitude: 42.5, longitude: -8.79)

let utc = TimeZone(secondsFromGMT: 0)!

/// A ride directory in a temporary folder of its own, and the stores opened on it.
class RideStoreTestCase: XCTestCase {

    private(set) var folder = URL(fileURLWithPath: "/")
    var root: URL { folder.appendingPathComponent("rides", isDirectory: true) }
    let clock = ManualClock()
    private let nextId = Locked(0)

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ride-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    func makeStore(onFailure: (@Sendable (String, Error) -> Void)? = nil) -> FileRideStore {
        FileRideStore(
            root: root,
            clock: clock,
            newId: { [nextId] in nextId.mutate { id in defer { id += 1 }; return "id\(id)" } },
            onFailure: onFailure
        )
    }

    func file(_ path: String) -> URL { root.appendingPathComponent(path) }

    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: file(path).path) }

    func text(_ path: String) throws -> String { String(decoding: try Data(contentsOf: file(path)), as: UTF8.self) }

    func write(_ text: String, to path: String) throws { try Data(text.utf8).write(to: file(path)) }

    func names(in directory: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
    }
}

extension FileRideStore {

    func open(_ segment: String, atSecond second: Int = 0, windowMinutes: Int64 = 15, name: String? = nil) {
        submit(.open(RideCommand.Open(
            segmentId: segment,
            sessionId: 1,
            vehicleId: "F8:55",
            vehicleName: name,
            startMillis: rideT0 + Int64(second) * 1_000,
            mergeWindowMillis: windowMinutes * 60_000
        )))
    }

    func append(_ segment: String, _ fixes: [Fix], events: [RideEvent] = []) {
        submit(.append(segmentId: segment, fixes: fixes, events: events))
    }

    func close(_ segment: String, atSecond second: Int, reason: String? = nil) {
        submit(.close(
            segmentId: segment,
            kind: .sessionClosed,
            reason: reason,
            endMillis: rideT0 + Int64(second) * 1_000
        ))
    }

    /// Ten seconds of riding, opened and closed.
    func ride(_ segment: String, fromSecond: Int, at start: LatLon = rideOrigin, windowMinutes: Int64 = 15) {
        open(segment, atSecond: fromSecond, windowMinutes: windowMinutes)
        append(segment, ridingFixes(10, fromSecond: fromSecond, from: start))
        close(segment, atSecond: fromSecond + 10)
    }

    func fixCounts(_ rideId: String) async -> [Int] {
        await load(rideId)?.segments.map(\.fixes.count) ?? []
    }
}
