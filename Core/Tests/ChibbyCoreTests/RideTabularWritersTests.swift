// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideTabularWritersTests: XCTestCase {

    private let track = PrivacyTrimmer.trim([[goldenFix, bareFix]], trimMeters: 0, zones: [])

    func testGeoJsonPutsLongitudeFirstAndLeavesOutAMissingAltitude() throws {
        let json = GeoJsonWriter.write(
            name: "A \"quoted\"\nride",
            properties: [("distanceMeters", .number(1_234.5)), ("movingSeconds", .integer(60))],
            track: track
        )
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let features = try XCTUnwrap(root["features"] as? [[String: Any]])
        let geometry = try XCTUnwrap(features.first?["geometry"] as? [String: Any])
        let properties = try XCTUnwrap(features.first?["properties"] as? [String: Any])

        XCTAssertEqual(root["type"] as? String, "FeatureCollection")
        XCTAssertEqual(features.count, 1)
        XCTAssertEqual(geometry["type"] as? String, "LineString")
        XCTAssertEqual(geometry["coordinates"] as? [[Double]], [[-8.8, 42.5, 12.34], [-8.79, 42.5]])
        XCTAssertEqual(properties["distanceMeters"] as? Double, 1_234.5)
        XCTAssertEqual(properties["movingSeconds"] as? Int, 60)
        XCTAssertEqual(properties["segment"] as? Int, 1)
        XCTAssertEqual(properties["name"] as? String, "A \"quoted\"\nride")
        XCTAssertEqual(properties["endTime"] as? String, "2026-06-14T09:31:00.000Z")
    }

    func testCsvHasAHeaderAndEmptyCellsForMissingFields() {
        XCTAssertEqual(CsvWriter.write(track).components(separatedBy: "\n"), [
            "segment,time,latitude,longitude,altitude_m,altitude_msl,speed_mps,bearing_deg,accuracy_m,"
                + "vertical_accuracy_m,satellites,pressure_hpa",
            "1,2026-06-14T09:30:00.000Z,42.5000000,-8.8000000,12.34,true,13.89,90.50,4.20,,9,1013.20",
            "1,2026-06-14T09:31:00.000Z,42.5000000,-8.7900000,,,,,,,,",
            "",
        ])
    }

    /// A spreadsheet runs a cell that starts like a formula: a ride titled "=HYPERLINK(...)" stays text.
    func testACellThatStartsLikeAFormulaIsKeptAsText() {
        XCTAssertEqual(CsvWriter.cell("=HYPERLINK(\"x\")"), "\"'=HYPERLINK(\"\"x\"\")\"")
        XCTAssertEqual(CsvWriter.cell("+34 600"), "'+34 600")
        XCTAssertEqual(CsvWriter.cell("@home"), "'@home")
        XCTAssertEqual(CsvWriter.cell("-1"), "'-1")
        XCTAssertEqual(CsvWriter.cell("Costa"), "Costa")
        XCTAssertEqual(CsvWriter.cell("a\r\nb"), "\"a\r\nb\"")
    }
}
