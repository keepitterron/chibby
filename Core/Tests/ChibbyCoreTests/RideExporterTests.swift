// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideExporterTests: XCTestCase {

    private var archive = URL(fileURLWithPath: "/")

    /// The fixes are 123 m and ten seconds apart: trimming 400 m drops the first four, so the export
    /// starts 40 s later.
    private let trimmedSettings = RideSettings(exportTrimMeters: 400)

    override func setUp() {
        archive = FileManager.default.temporaryDirectory.appendingPathComponent("ride-tests-\(UUID().uuidString).zip")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: archive)
    }

    private func ride(_ id: String, title: String?, offsetHours: Int64 = 0) -> LoadedRide {
        let start = rideT0 + offsetHours * 3_600_000
        let fixes = (0...10).map {
            Fix(timeMillis: start + Int64($0) * 10_000, latitude: 42.5, longitude: -8.8 + Double($0) * 0.0015)
        }
        let summary = RideSummary(
            summaryVersion: 1,
            startMillis: start,
            endMillis: start + 100_000,
            distanceMeters: 1_230,
            durationMillis: 100_000,
            movingMillis: 90_000
        )
        return loaded(
            RideDocument(id: id, title: title, vehicleName: "CB650R", segmentIds: ["s"], summary: summary),
            fixes
        )
    }

    private func loaded(_ document: RideDocument, _ fixes: [Fix]) -> LoadedRide {
        let segment = SegmentDocument(
            id: "s",
            startMillis: fixes[0].timeMillis,
            endMillis: fixes[fixes.count - 1].timeMillis,
            closeKind: .sessionClosed
        )
        return LoadedRide(document: document, segments: [LoadedSegment(document: segment, fixes: fixes, events: [])])
    }

    /// The entries of the archive in file order, read from their local headers, with every checksum
    /// checked and the central directory's count compared.
    private func entries() throws -> [(name: String, text: String)] {
        let bytes = [UInt8](try Data(contentsOf: archive))
        func number(_ offset: Int, _ size: Int) -> Int {
            (0..<size).reduce(0) { $0 | Int(bytes[offset + $1]) << (8 * $1) }
        }
        var out: [(name: String, text: String)] = []
        var offset = 0
        while number(offset, 4) == 0x0403_4b50 {
            let size = number(offset + 18, 4)
            let nameEnd = offset + 30 + number(offset + 26, 2)
            let contents = Data(bytes[nameEnd..<nameEnd + size])
            XCTAssertEqual(Int(Crc32.of(contents)), number(offset + 14, 4))
            out.append((
                String(decoding: bytes[offset + 30..<nameEnd], as: UTF8.self),
                String(decoding: contents, as: UTF8.self)
            ))
            offset = nameEnd + size
        }
        XCTAssertEqual(number(offset, 4), 0x0201_4b50)
        XCTAssertEqual(number(bytes.count - 22, 4), 0x0605_4b50)
        XCTAssertEqual(number(bytes.count - 12, 2), out.count)
        XCTAssertEqual(number(bytes.count - 6, 4), offset)
        return out
    }

    func testTheChecksumIsThePublishedOne() {
        XCTAssertEqual(Crc32.of(Data("123456789".utf8)), 0xCBF4_3926)
    }

    func testTheLogZipCarriesOneGpxPerRideAndOneSummaryLinePerRide() throws {
        let rides = [ride("a", title: "Costa"), ride("b", title: nil, offsetHours: 30), ride("c", title: "Costa")]
        try RideExporter.writeLogZip(rides, settings: RideSettings(), timeZone: utc, to: archive)

        let files = try entries()
        XCTAssertEqual(files.map(\.name), [
            "2026-06-14 Costa.gpx", "2026-06-15 15-30.gpx", "2026-06-14 Costa (2).gpx", "rides.csv",
        ])
        let csv = files[3].text
        XCTAssertEqual(csv, RideExporter.summaryCsv(rides, settings: RideSettings(), timeZone: utc))
        let lines = csv.split(separator: "\n")
        XCTAssertEqual(lines.count, 4)
        XCTAssertEqual(String(lines[0]), RideExporter.summaryHeader)
        XCTAssertTrue(lines[1].hasPrefix("a,Costa,CB650R,2026-06-14T09:30:00.000Z,2026-06-14T09:31:40.000Z,"))
        XCTAssertTrue(lines.allSatisfy { $0.filter { $0 == "," }.count == 12 })
    }

    func testTheTrimSettingAppliesToTheZipToo() throws {
        try RideExporter.writeLogZip([ride("a", title: "Costa")], settings: trimmedSettings, timeZone: utc, to: archive)

        let files = try entries()
        XCTAssertFalse(files[0].text.contains("lon=\"-8.8000000\""))
        XCTAssertTrue(files[1].text.contains(",2026-06-14T09:30:40.000Z,"))
        XCTAssertFalse(files[1].text.contains(",1230.00,"))
    }

    func testTheLogOfALibraryIsExportedRideByRide() async throws {
        let root = archive.deletingPathExtension()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileRideStore(root: root, clock: ManualClock())
        store.ride("a", fromSecond: 0, windowMinutes: 0)
        store.ride("b", fromSecond: 3_600, windowMinutes: 0)
        await store.flush()

        try await RideExporter.writeLogZip(of: store, settings: RideSettings(), timeZone: utc, to: archive)

        XCTAssertEqual(try entries().map(\.name), ["2026-06-14 10-30.gpx", "2026-06-14 09-30.gpx", "rides.csv"])
    }

    private func fileName(_ title: String?, settings: RideSettings = RideSettings()) -> String {
        RideExporter.fileName(for: ride("a", title: title), fileExtension: "gpx", settings: settings, timeZone: utc)
    }

    func testFileNamesAreSafeAndCarryTheDate() {
        XCTAssertEqual(fileName("Costa/a Illa"), "2026-06-14 Costa a Illa.gpx")
        XCTAssertEqual(fileName(nil), "2026-06-14 09-30.gpx")
        XCTAssertEqual(fileName("///"), "2026-06-14 09-30.gpx")
    }

    private func write(_ ride: LoadedRide, _ format: RideExportFormat, _ settings: RideSettings) -> String {
        RideExporter.write(ride, format: format, settings: settings, timeZone: utc)
    }

    func testTheGpxOfATrimmedRideStartsAtItsFirstExportedFix() {
        for title in ["Costa", nil] {
            let gpx = write(ride("a", title: title), .gpx, trimmedSettings)
            XCTAssertTrue(gpx.contains("<time>2026-06-14T09:30:40.000Z</time>\n  </metadata>"))
        }
    }

    func testTheGeoJsonDistanceIsThatOfTheTrimmedTrack() {
        let geoJson = write(ride("a", title: "Costa"), .geoJson, trimmedSettings)

        XCTAssertFalse(geoJson.contains("1230"))
        XCTAssertTrue(geoJson.contains("\"distanceMeters\":"))
    }

    func testAStopOnTheExportedTrackIsWrittenAsAWaypoint() {
        let fixes = (0...30).map { i -> Fix in
            let step = i <= 5 ? i : (i > 25 ? i - 20 : 5)
            return Fix(
                timeMillis: rideT0 + Int64(i) * 10_000,
                latitude: 42.5,
                longitude: -8.8 + Double(step) * 0.0015,
                speedMps: i < 5 || i > 25 ? 10 : 0
            )
        }
        let stopped = loaded(RideDocument(id: "s", title: "Stop", segmentIds: ["s"]), fixes)

        XCTAssertTrue(write(stopped, .gpx, RideSettings()).contains("<wpt "))
    }

    func testATrackThatCannotBeReadIsNotExported() {
        let unreadable = LoadedRide(document: RideDocument(id: "a"), segments: [
            LoadedSegment(document: nil, fixes: [goldenFix], events: [], readable: false),
        ])
        XCTAssertEqual(RideExporter.trimmed(unreadable, settings: RideSettings()).segments, [])
    }
}
