// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideGpxWriterTests: XCTestCase {

    private let expected = """
    <?xml version="1.0" encoding="UTF-8"?>
    <gpx version="1.1" creator="Chibby" xmlns="http://www.topografix.com/GPX/1/1" xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v2">
      <metadata>
        <name>A Illa &amp; Cambados</name>
        <time>2026-06-14T09:30:00.000Z</time>
      </metadata>
      <trk>
        <name>A Illa &amp; Cambados</name>
        <trkseg>
          <trkpt lat="42.5000000" lon="-8.8000000">
            <ele>12.34</ele>
            <time>2026-06-14T09:30:00.000Z</time>
            <extensions><gpxtpx:TrackPointExtension><gpxtpx:speed>13.89</gpxtpx:speed><gpxtpx:course>90.50</gpxtpx:course></gpxtpx:TrackPointExtension></extensions>
          </trkpt>
          <trkpt lat="42.5000000" lon="-8.7900000">
            <time>2026-06-14T09:31:00.000Z</time>
          </trkpt>
        </trkseg>
      </trk>
    </gpx>

    """

    private func track(_ segments: [Fix]...) -> ExportableTrack {
        PrivacyTrimmer.trim(segments, trimMeters: 0, zones: [])
    }

    func testGoldenDocumentCharacterByCharacter() {
        XCTAssertEqual(
            GpxWriter.write(name: "A Illa & Cambados", startMillis: rideT0, track: track([goldenFix, bareFix])),
            expected
        )
    }

    func testTwoSegmentsAreTwoTrksegs() {
        let gpx = GpxWriter.write(name: "x", startMillis: rideT0, track: track([goldenFix], [bareFix]))
        XCTAssertEqual(gpx.components(separatedBy: "<trkseg>").count - 1, 2)
    }

    func testStopsAreWaypointsWhenAskedFor() {
        let stop = Stop(kind: .stopped, latitude: 42.5, longitude: -8.8, startMillis: rideT0, durationMillis: 150_000)

        let gpx = GpxWriter.write(name: "x", startMillis: rideT0, track: track([goldenFix]), waypoints: [stop])

        XCTAssertTrue(gpx.contains(
            "  <wpt lat=\"42.5000000\" lon=\"-8.8000000\">\n    <time>2026-06-14T09:30:00.000Z</time>\n"
                + "    <name>Stop</name>\n  </wpt>\n  <trk>"
        ))
    }

    func testTheNameLosesWhatXmlRefuses() {
        XCTAssertEqual(GpxWriter.escape("<a>\"b'\u{1}\tç"), "&lt;a&gt;&quot;b&apos;\tç")
    }

    func testTimesAreCalendarDatesAcrossLeapDaysAndTheEpoch() {
        XCTAssertEqual(ExportFormat.time(1_709_164_799_999), "2024-02-28T23:59:59.999Z")
        XCTAssertEqual(ExportFormat.time(1_709_164_800_000), "2024-02-29T00:00:00.000Z")
        XCTAssertEqual(ExportFormat.time(1_735_689_600_000), "2025-01-01T00:00:00.000Z")
        XCTAssertEqual(ExportFormat.time(951_782_400_000), "2000-02-29T00:00:00.000Z")
        XCTAssertEqual(ExportFormat.time(0), "1970-01-01T00:00:00.000Z")
        XCTAssertEqual(ExportFormat.time(-1), "1969-12-31T23:59:59.999Z")
    }

    func testLocalTimesFollowTheZoneAndItsSummerTime() throws {
        let amsterdam = try XCTUnwrap(TimeZone(identifier: "Europe/Amsterdam"))
        XCTAssertEqual(ExportFormat.clock(rideT0, in: amsterdam, separator: ":"), "11:30")
        // 2025-12-31T23:30:00Z
        XCTAssertEqual(ExportFormat.day(1_767_223_800_000, in: amsterdam), "2026-01-01")
        XCTAssertEqual(ExportFormat.clock(1_767_223_800_000, in: amsterdam, separator: "-"), "00-30")
    }
}
