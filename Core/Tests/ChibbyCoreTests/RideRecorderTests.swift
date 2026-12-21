// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideRecorderTests: XCTestCase {

    /// Keeps every command, and optionally passes it on.
    private final class CommandLog: RideCommandSink {
        private let log = Locked<[RideCommand]>([])

        func submit(_ command: RideCommand) { log.mutate { $0.append(command) } }

        var all: [RideCommand] { log.value }

        var appends: [(fixes: [Fix], events: [RideEvent])] {
            all.compactMap { command in
                if case .append(_, let fixes, let events) = command { return (fixes, events) }
                return nil
            }
        }

        var batchSizes: [Int] { appends.map(\.fixes.count) }
        var fixes: [Fix] { appends.flatMap(\.fixes) }
        var events: [RideEvent] { appends.flatMap(\.events) }

        var markers: [RideEvent.Marker] {
            events.compactMap { if case .marker(let marker) = $0 { return marker } else { return nil } }
        }

        var weather: [RideEvent.Weather] {
            events.compactMap { if case .weather(let weather) = $0 { return weather } else { return nil } }
        }

        var samplings: [GnssRequest] {
            events.compactMap { if case .samplingChanged(let change) = $0 { return change.request } else { return nil } }
        }
    }

    /// A barometer that counts who is reading it.
    private final class FakePressure: PressureSource {
        let readers = Locked(0)
        let overlapped = Locked(false)
        let hpa = ObservableValue(1_000.0)

        func readings() -> AsyncStream<Double> {
            let count = readers.mutate { count -> Int in count += 1; return count }
            if count > 1 { overlapped.value = true }
            let upstream = hpa.updates()
            return AsyncStream { continuation in
                let task = Task { for await value in upstream { continuation.yield(value) } }
                continuation.onTermination = { [readers] _ in
                    task.cancel()
                    readers.mutate { $0 -= 1 }
                }
            }
        }
    }

    private let requests = Locked<[GnssRequest?]>([])
    private lazy var positions = RideFixFeed { [requests] request in requests.mutate { $0.append(request) } }
    private let pressure = FakePressure()
    private let battery = ObservableValue(BatteryState(percent: 40, charging: false))
    private let locationAvailable = ObservableValue(true)
    private let weather = ObservableValue<WeatherInfo?>(nil)
    private let markers = EventBroadcaster<MarkerKind>(bufferingPolicy: .unbounded)
    private let markersFollowed = Locked(false)
    private let settings = ObservableValue(RideSettings())
    private let commands = CommandLog()
    private let clock = ManualClock()
    private let session = RideSessionInfo(vehicleId: "F8:55", vehicleName: "CB650R", sessionId: 7)

    private func makeRecorder(sink: (any RideCommandSink)? = nil) -> RideRecorder {
        let clock = clock
        let start = clock.now
        return RideRecorder(
            sink: sink ?? commands,
            positions: positions,
            pressure: pressure,
            conditions: RideDeviceConditions(battery: battery, locationAvailable: locationAvailable),
            signals: RideSignals(
                weather: { [weather] in weather.updates() },
                markers: { [markers, markersFollowed] in
                    let stream = markers.subscribe()
                    markersFollowed.value = true
                    return stream
                }
            ),
            settings: settings,
            clock: clock,
            now: {
                let elapsed = (clock.now - start).components
                return rideT0 + elapsed.seconds * 1_000 + elapsed.attoseconds / 1_000_000_000_000_000
            },
            newId: { "seg" }
        )
    }

    /// Sends `fixes`, all of which the filter accepts, and waits for the last to be recorded.
    private func send(_ fixes: [Fix], to recorder: RideRecorder, meters: Double) async {
        fixes.forEach(positions.send)
        await eventually("the fixes were not recorded") {
            guard let live = recorder.live else { return false }
            return live.status == .recording && abs(live.distanceMeters - meters) < 0.01
        }
    }

    /// Lets the batch interval pass.
    private func passBatch() async {
        await settle()
        await clock.advance(by: .milliseconds(10_001))
    }

    func testStartingOpensASegmentForTheSession() {
        let recorder = makeRecorder()
        recorder.start(session)

        XCTAssertEqual(commands.all.first, .open(RideCommand.Open(
            segmentId: "seg",
            sessionId: 7,
            vehicleId: "F8:55",
            vehicleName: "CB650R",
            startMillis: rideT0,
            mergeWindowMillis: 15 * 60_000
        )))
        XCTAssertEqual(recorder.live, LiveRide(
            segmentId: "seg",
            startMillis: rideT0,
            distanceMeters: 0,
            status: .waitingForFix
        ))
    }

    func testLiveDistanceIgnoresStationaryDrift() async {
        let recorder = makeRecorder()
        recorder.start(session)
        await send(
            [fixAt(0, rideOrigin, speed: 0), fixAt(1, east(rideOrigin, 4), speed: 0)],
            to: recorder,
            meters: 0
        )
        recorder.stop(reason: nil)
        XCTAssertNil(recorder.live)
    }

    func testTwentyFiveFixesAreDeliveredInTwoBatches() async {
        let recorder = makeRecorder()
        recorder.start(session)

        await send(ridingFixes(25), to: recorder, meters: 240)
        XCTAssertEqual(commands.batchSizes, [20])

        await passBatch()
        XCTAssertEqual(commands.batchSizes, [20, 5])

        await send(ridingFixes(1, fromSecond: 25, from: east(rideOrigin, 250)), to: recorder, meters: 250)
        await passBatch()
        XCTAssertEqual(commands.batchSizes, [20, 5, 1])
    }

    func testARejectedFixNeverReachesTheStore() async {
        let recorder = makeRecorder()
        recorder.start(session)

        positions.send(fixAt(0, rideOrigin, accuracy: 80))
        positions.send(fixAt(1, LatLon(latitude: .nan, longitude: 0)))
        await passBatch()

        XCTAssertEqual(commands.fixes, [])
        XCTAssertEqual(recorder.live?.status, .waitingForFix)
    }

    func testLowBatteryAsksForANewRequestAndRecordsIt() async {
        let recorder = makeRecorder()
        recorder.start(session)

        battery.value = BatteryState(percent: 12, charging: false)
        await eventually { self.requests.value.count == 2 }
        await passBatch()

        XCTAssertEqual(requests.value.map { $0?.intervalMillis }, [1_000, 3_000])
        XCTAssertEqual(commands.samplings, requests.value.compactMap { $0 })
        XCTAssertNotNil(recorder.live)
    }

    func testALongStopAsksForFewerFixesUntilTheRideGoesOn() async {
        let recorder = makeRecorder()
        recorder.start(session)
        await send([fixAt(0, rideOrigin, speed: 0), fixAt(180, rideOrigin, speed: 0)], to: recorder, meters: 0)
        await eventually { self.requests.value.count == 2 }

        positions.send(fixAt(190, rideOrigin, speed: 5))
        await eventually { self.requests.value.count == 3 }

        XCTAssertEqual(requests.value.map { $0?.intervalMillis }, [1_000, 10_000, 1_000])
        recorder.stop(reason: nil)
    }

    func testCriticalBatteryClosesTheSegmentAndStopsAsking() async {
        let recorder = makeRecorder()
        recorder.start(session)
        await send(ridingFixes(3), to: recorder, meters: 20)

        battery.value = BatteryState(percent: 4, charging: false)
        await eventually { recorder.live == nil }

        XCTAssertEqual(
            commands.all.last,
            .close(segmentId: "seg", kind: .lowBattery, reason: nil, endMillis: rideT0)
        )
        XCTAssertEqual(commands.fixes.count, 3)
        XCTAssertEqual(commands.markers.map(\.kind), [.lowBattery])
        XCTAssertEqual(requests.value.last, .some(nil))
        await eventually { self.pressure.readers.value == 0 }
    }

    func testLiveFollowsTheRide() async {
        let recorder = makeRecorder()
        let updates = StreamLog(recorder.liveUpdates())
        await eventually { updates.all.count == 1 }
        recorder.start(session)
        await eventually { updates.all.last??.status == .waitingForFix }

        await send(ridingFixes(11), to: recorder, meters: 100)
        await eventually { updates.all.last??.status == .recording }

        recorder.stop(reason: nil)
        await eventually { updates.all.last == .some(nil) }
    }

    func testEachNewWeatherReadingIsOneEventInCelsius() async {
        let recorder = makeRecorder()
        recorder.start(session)
        for timestamp in [Int64(1), 2] {
            weather.value = WeatherInfo(
                locationName: "A Illa",
                temperature: 68,
                temperatureUnit: "°F",
                type: .clear,
                timestamp: timestamp
            )
            await settle()
        }
        await passBatch()

        XCTAssertEqual(commands.weather.map(\.celsius), [20])
        XCTAssertEqual(commands.weather.map(\.place), ["A Illa"])
        recorder.stop(reason: nil)
    }

    func testAReadingThatOnlyRenamesThePlaceIsNoNewEvent() async {
        let recorder = makeRecorder()
        recorder.start(session)
        for (place, temperature) in [("Fisterra", 12), ("Corcubión", 12), ("Corcubión", 11)] {
            weather.value = WeatherInfo(locationName: place, temperature: temperature, type: .cloudy, timestamp: 1)
            await settle()
        }
        await passBatch()

        XCTAssertEqual(commands.weather.map(\.celsius), [12, 11])
        recorder.stop(reason: nil)
    }

    func testAMarkerCarriesThePositionOfTheLastFix() async {
        let recorder = makeRecorder()
        recorder.start(session)
        await send(ridingFixes(1), to: recorder, meters: 0)
        await eventually { self.markersFollowed.value }

        markers.emit(.callIncoming)
        await passBatch()

        XCTAssertEqual(commands.markers, [
            RideEvent.Marker(timeMillis: rideT0, latitude: 42.5, longitude: rideOrigin.longitude, kind: .callIncoming),
        ])
        recorder.stop(reason: nil)
    }

    func testStoppingDeliversWhatIsPendingAndClosesBeforeItReturns() async {
        let recorder = makeRecorder()
        recorder.start(session)
        await send(ridingFixes(3), to: recorder, meters: 20)

        recorder.stop(reason: "DISCONNECT")

        XCTAssertEqual(commands.batchSizes, [3])
        XCTAssertEqual(
            commands.all.last,
            .close(segmentId: "seg", kind: .sessionClosed, reason: "DISCONNECT", endMillis: rideT0)
        )
        XCTAssertEqual(requests.value.last, .some(nil))
        XCTAssertNil(recorder.live)
        XCTAssertEqual(clock.pendingTimerCount, 0)

        let count = commands.all.count
        positions.send(fixAt(10, rideOrigin))
        recorder.stop(reason: "AGAIN")
        await passBatch()
        XCTAssertEqual(commands.all.count, count)
    }

    func testStartingAgainClosesTheRecordingInProgress() async {
        let recorder = makeRecorder()
        recorder.start(session)
        await eventually { self.pressure.readers.value == 1 }
        recorder.start(session)
        await settle()

        XCTAssertEqual(commands.all.filter { if case .open = $0 { return true } else { return false } }.count, 2)
        XCTAssertTrue(commands.all.contains(
            .close(segmentId: "seg", kind: .sessionClosed, reason: "REPLACED", endMillis: rideT0)
        ))
        XCTAssertEqual(requests.value.map { $0 != nil }, [true, false, true])
        await eventually { self.pressure.readers.value == 1 }
        XCTAssertFalse(pressure.overlapped.value)
        recorder.stop(reason: nil)
    }

    func testWithoutLocationNoFixIsAskedForUntilItIsAvailable() async {
        locationAvailable.value = false
        let recorder = makeRecorder()
        recorder.start(session)
        await settle()

        XCTAssertEqual(requests.value, [])
        XCTAssertEqual(pressure.readers.value, 0)
        XCTAssertEqual(recorder.live?.status, .locationUnavailable)

        locationAvailable.value = true
        await eventually { self.requests.value.count == 1 && self.pressure.readers.value == 1 }
        XCTAssertEqual(recorder.live?.status, .waitingForFix)
        await passBatch()
        XCTAssertEqual(commands.markers.map(\.kind), [.gnssDisabled])
        recorder.stop(reason: nil)
    }

    func testLosingLocationMidRideStopsAskingAndKeepsTheSegment() async {
        let recorder = makeRecorder()
        recorder.start(session)
        await send(ridingFixes(3), to: recorder, meters: 20)

        locationAvailable.value = false
        await eventually { recorder.live?.status == .locationUnavailable }
        XCTAssertEqual(requests.value.last, .some(nil))
        await eventually { self.pressure.readers.value == 0 }

        locationAvailable.value = true
        await eventually { recorder.live?.status == .recording }
        await send(ridingFixes(1, fromSecond: 3, from: east(rideOrigin, 30)), to: recorder, meters: 30)
        recorder.stop(reason: nil)
        XCTAssertEqual(commands.fixes.count, 4)
    }

    func testADisabledLogRecordsNothing() async {
        settings.value = RideSettings(enabled: false)
        let recorder = makeRecorder()
        recorder.start(session)
        await settle()

        XCTAssertEqual(commands.all, [])
        XCTAssertEqual(requests.value, [])
        XCTAssertNil(recorder.live)
    }

    func testTurningTheLogOffMidRideClosesTheSegment() async {
        let recorder = makeRecorder()
        recorder.start(session)

        settings.value = RideSettings(enabled: false)
        await eventually { recorder.live == nil }

        XCTAssertEqual(
            commands.all.last,
            .close(segmentId: "seg", kind: .sessionClosed, reason: "RIDE_LOG_OFF", endMillis: rideT0)
        )
        XCTAssertEqual(requests.value.last, .some(nil))
    }

    func testAFixCarriesTheLastPressure() async {
        let recorder = makeRecorder()
        recorder.start(session)
        await eventually { self.pressure.readers.value == 1 }
        await settle()
        await send(ridingFixes(1), to: recorder, meters: 0)
        recorder.stop(reason: nil)

        XCTAssertEqual(commands.fixes.map(\.pressureHpa), [1_000])
    }

    func testReleasingTheRecorderClosesTheSegment() async {
        var recorder: RideRecorder? = makeRecorder()
        recorder?.start(session)
        recorder = nil

        // An input being handled at that moment keeps the recorder until it is done.
        await eventually {
            self.commands.all.last == .close(
                segmentId: "seg",
                kind: .sessionClosed,
                reason: nil,
                endMillis: rideT0
            )
        }
    }

    func testARecordedRideCanBeListedLoadedAndExported() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ride-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FileRideStore(root: folder, clock: clock)
        let recorder = makeRecorder(sink: store)
        recorder.start(session)
        await send(ridingFixes(30), to: recorder, meters: 290)
        recorder.stop(reason: "DISCONNECT")
        await store.flush()

        let document = try XCTUnwrap(store.rides.first)
        XCTAssertEqual(document.vehicleId, "F8:55")
        XCTAssertEqual(try XCTUnwrap(document.summary).distanceMeters, 290, accuracy: 0.5)
        let loaded = await store.load(document.id)
        let ride = try XCTUnwrap(loaded)
        XCTAssertEqual(ride.segments.map(\.fixes.count), [30])
        let gpx = RideExporter.write(ride, format: .gpx, settings: settings.value, timeZone: utc)
        XCTAssertEqual(gpx.components(separatedBy: "<trkpt ").count - 1, 30)
    }
}
