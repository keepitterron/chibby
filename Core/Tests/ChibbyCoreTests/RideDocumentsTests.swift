// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideDocumentsTests: XCTestCase {

    private let marker = RideEvent.marker(
        RideEvent.Marker(timeMillis: rideT0, latitude: 42.5, longitude: -8.8, kind: .callIncoming)
    )
    private let weather = RideEvent.weather(RideEvent.Weather(
        timeMillis: rideT0 + 1,
        latitude: nil,
        longitude: nil,
        celsius: 21,
        condition: .clear,
        caption: .clear,
        place: "Fisterra"
    ))
    private let sampling = RideEvent.samplingChanged(RideEvent.SamplingChanged(
        timeMillis: rideT0 + 2,
        latitude: 42.5,
        longitude: -8.8,
        request: GnssRequest(intervalMillis: 10_000, minDistanceMeters: 0, maxUpdateDelayMillis: 10_000)
    ))

    /// The members of a JSON object, for comparing layouts whatever the order of the keys.
    private func object(_ json: String) throws -> NSDictionary {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? NSDictionary)
    }

    func testEveryEventKindSurvivesItsLine() throws {
        for event in [marker, weather, sampling] {
            XCTAssertEqual(RideEventCodec.decodeLines(try RideEventCodec.encodeLine(event)).events, [event])
        }
    }

    func testTheStoredLayoutOfEveryEventKind() throws {
        XCTAssertEqual(
            try object(RideEventCodec.encodeLine(marker)),
            try object(#"{"type":"marker","timeMillis":1781429400000,"latitude":42.5,"longitude":-8.8,"kind":"CALL_INCOMING"}"#)
        )
        XCTAssertEqual(
            try object(RideEventCodec.encodeLine(weather)),
            try object(#"{"type":"weather","timeMillis":1781429400001,"celsius":21.0,"condition":"CLEAR","caption":"CLEAR","place":"Fisterra"}"#)
        )
        XCTAssertEqual(
            try object(RideEventCodec.encodeLine(sampling)),
            try object(#"{"type":"sampling","timeMillis":1781429400002,"latitude":42.5,"longitude":-8.8,"request":{"intervalMillis":10000,"minDistanceMeters":0.0,"maxUpdateDelayMillis":10000}}"#)
        )
    }

    func testALineHoldsNoNewline() throws {
        XCTAssertFalse(try RideEventCodec.encodeLine(weather).contains("\n"))
    }

    func testACorruptLineIsSkippedAndCounted() throws {
        let text = try [
            RideEventCodec.encodeLine(marker),
            #"{"type":"marker","time"#,
            "",
            RideEventCodec.encodeLine(sampling),
        ].joined(separator: "\n")

        XCTAssertEqual(
            RideEventCodec.decodeLines(text),
            DecodedEvents(events: [marker, sampling], corruptLines: 1)
        )
    }

    func testARideDocumentWithOnlySomeFieldsReads() throws {
        let document = try RideJson.decodeRide(#"{"id":"r1","segmentIds":["s1"],"someFutureField":3}"#)
        XCTAssertEqual(document, RideDocument(id: "r1", segmentIds: ["s1"]))
    }

    func testAFieldThatHoldsItsDefaultIsNotWritten() throws {
        XCTAssertEqual(try RideJson.encodeRide(RideDocument(id: "r1")), #"{"id":"r1"}"#)

        let summary = RideSummary(
            summaryVersion: 5,
            startMillis: 1,
            endMillis: 2,
            distanceMeters: 3.5,
            durationMillis: 4,
            movingMillis: 5
        )
        XCTAssertEqual(
            try object(RideJson.encode(summary)),
            try object(#"{"summaryVersion":5,"startMillis":1,"endMillis":2,"distanceMeters":3.5,"durationMillis":4,"movingMillis":5}"#)
        )
        XCTAssertEqual(try RideJson.decode(RideJson.encode(summary)), summary)
    }

    func testTheVehicleIsStoredAsItsAddress() throws {
        let json = try object(RideJson.encodeRide(RideDocument(id: "r1", vehicleId: "F8:55", vehicleName: "CB650R")))
        XCTAssertEqual(json, ["id": "r1", "vehicleAddress": "F8:55", "vehicleName": "CB650R"])
    }

    func testAFullRideDocumentSurvivesTheRoundTrip() throws {
        let document = RideDocument(
            id: "r1",
            title: "Costa",
            notes: "Viento",
            favorite: true,
            vehicleId: "F8:55",
            vehicleName: "CB650R",
            segmentIds: ["s1"],
            summary: RideSummarizer.summarize([referenceRide], events: [weather]),
            unsupported: true
        )
        XCTAssertEqual(try RideJson.decodeRide(RideJson.encodeRide(document)), document)
    }

    func testASegmentDocumentSurvivesTheRoundTrip() throws {
        let segment = SegmentDocument(
            id: "s1",
            sessionId: 7,
            startMillis: rideT0,
            endMillis: rideT0 + 60_000,
            closeKind: .truncated,
            fixCount: 61
        )
        XCTAssertEqual(try RideJson.decodeSegment(RideJson.encodeSegment(segment)), segment)
    }

    func testSettingsWithMissingFieldsReadAsTheirDefaults() throws {
        let settings: RideSettings = try RideJson.decode(#"{"exportTrimMeters":300}"#)
        XCTAssertEqual(settings, RideSettings(exportTrimMeters: 300))
        XCTAssertEqual(RideSettings(mergeWindowMinutes: 90).mergeWindowMillis, 3_600_000)
    }
}
