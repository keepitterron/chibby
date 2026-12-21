// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideTrackCodecTests: XCTestCase {

    private func bytes(_ text: String) -> Data {
        Data(text.split(separator: " ").compactMap { UInt8($0, radix: 16) })
    }

    private var goldenRecord: Data {
        bytes(
            "c0 71 77 c5 9e 01 00 00 40 fc 54 19 00 3a c1 fa d2 04 00 00 "
                + "6d 05 5a 23 2a 00 ff ff 03 09 94 27"
        )
    }

    private var goldenHeader: Data { bytes("4f 53 52 54 01 00 20 00 c0 71 77 c5 9e 01 00 00") }

    func testGoldenRecordIsByteExact() {
        XCTAssertEqual(TrackCodec.encode(goldenFix), goldenRecord)
    }

    func testGoldenHeaderIsByteExact() {
        XCTAssertEqual(TrackCodec.header(createdMillis: rideT0), goldenHeader)
    }

    func testGoldenRecordDecodesToTheSameFix() throws {
        XCTAssertEqual(
            try TrackCodec.decode(goldenHeader + goldenRecord),
            Track(createdMillis: rideT0, fixes: [goldenFix])
        )
    }

    func testEveryAbsentFieldSurvivesTheRoundTrip() throws {
        let bare = Fix(timeMillis: rideT0, latitude: -33.8688, longitude: 151.2093)
        let track = try TrackCodec.decode(goldenHeader + TrackCodec.encode(bare))
        XCTAssertEqual(track.fixes, [bare])
    }

    func testAnAbsentAltitudeIsWrittenAsTheSentinel() {
        XCTAssertEqual(TrackCodec.encode(bareFix)[16..<20], bytes("00 00 00 80"))
    }

    func testValuesOutOfRangeAreClampedAndNotANumberIsAbsent() throws {
        let odd = Fix(
            timeMillis: rideT0,
            latitude: 42.5,
            longitude: -8.8,
            altitudeMeters: .nan,
            altitudeIsMsl: true,
            speedMps: -1,
            bearingDegrees: .nan,
            horizontalAccuracyMeters: 1e9,
            satellites: 400
        )
        let fix = try XCTUnwrap(TrackCodec.decode(goldenHeader + TrackCodec.encode(odd)).fixes.first)

        XCTAssertNil(fix.altitudeMeters)
        XCTAssertFalse(fix.altitudeIsMsl)
        XCTAssertEqual(fix.speedMps, 0)
        XCTAssertNil(fix.bearingDegrees)
        XCTAssertEqual(fix.horizontalAccuracyMeters, 6_553.4)
        XCTAssertEqual(fix.satellites, 254)
    }

    func testAHalfWrittenLastRecordIsIgnored() throws {
        let data = goldenHeader + goldenRecord + goldenRecord.prefix(7)

        XCTAssertEqual(try TrackCodec.decode(data).fixes.count, 1)
        XCTAssertEqual(TrackCodec.completeLength(data.count), 16 + 32)
    }

    func testARecordWhoseTimeIsNotADateIsSkipped() throws {
        let damaged = Data(repeating: 0x7f, count: TrackCodec.recordSize)
        let track = try TrackCodec.decode(goldenHeader + damaged + goldenRecord)
        XCTAssertEqual(track.fixes, [goldenFix])
    }

    func testAnUnknownVersionIsRefused() {
        var header = goldenHeader
        header[4] = 2
        XCTAssertThrowsError(try TrackCodec.decode(header + goldenRecord)) {
            XCTAssertEqual($0 as? TrackError, .unsupportedVersion(2))
        }
    }

    func testAFileWithoutTheMagicIsRefused() {
        XCTAssertThrowsError(try TrackCodec.decode(Data(count: 48))) {
            XCTAssertEqual($0 as? TrackError, .invalid("Not a ride track"))
        }
    }
}
