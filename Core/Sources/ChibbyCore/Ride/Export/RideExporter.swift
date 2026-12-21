// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

public enum RideExportFormat: CaseIterable, Sendable {
    case gpx
    case geoJson
    case csv

    public var fileExtension: String {
        switch self {
        case .gpx: return "gpx"
        case .geoJson: return "geojson"
        case .csv: return "csv"
        }
    }

    public var mimeType: String {
        switch self {
        case .gpx: return "application/gpx+xml"
        case .geoJson: return "application/geo+json"
        case .csv: return "text/csv"
        }
    }
}

/// Every export goes through here, and every track through ``PrivacyTrimmer`` with the rider's
/// settings. What travels with the track (its start, distance, times, stops and the untitled name) is
/// measured on the trimmed track, never read from the stored summary: that one knows where the hidden
/// part was.
public enum RideExporter {

    public static let summaryHeader = "id,title,vehicle,start,end,distance_m,duration_s,moving_s,"
        + "average_moving_speed_mps,max_speed_mps,elevation_gain_m,elevation_loss_m,favorite"

    /// The part of a ride that may leave the phone.
    public static func trimmed(_ ride: LoadedRide, settings: RideSettings) -> ExportableTrack {
        PrivacyTrimmer.trim(
            ride.segments.filter(\.readable).map(\.fixes),
            trimMeters: settings.exportTrimMeters,
            zones: settings.privateZones
        )
    }

    /// The contents of the exported file. `timeZone` only names an untitled ride: every time in the
    /// file is UTC.
    public static func write(
        _ ride: LoadedRide,
        format: RideExportFormat,
        settings: RideSettings,
        timeZone: TimeZone = .current
    ) -> String {
        let track = trimmed(ride, settings: settings)
        let start = startMillis(of: track)
        let name = title(of: ride.document, startMillis: start, in: timeZone)
        switch format {
        case .gpx:
            let stops = track.segments.flatMap(Stops.detect)
            return GpxWriter.write(name: name, startMillis: start, track: track, waypoints: stops)
        case .geoJson:
            let summary = RideSummarizer.summarize(track.segments)
            return GeoJsonWriter.write(name: name, properties: properties(ride.document, summary), track: track)
        case .csv:
            return CsvWriter.write(track)
        }
    }

    /// `yyyy-MM-dd <title>.<ext>`, or `yyyy-MM-dd HH-mm.<ext>` for an untitled ride, dated by the first
    /// exported fix; nothing a file system refuses.
    public static func fileName(
        for ride: LoadedRide,
        fileExtension: String,
        settings: RideSettings,
        timeZone: TimeZone = .current
    ) -> String {
        "\(baseName(for: ride, track: trimmed(ride, settings: settings), in: timeZone)).\(fileExtension)"
    }

    /// The whole log as a ZIP file at `url`: one GPX per ride and a `rides.csv` with one summary line
    /// per ride.
    public static func writeLogZip(
        _ rides: [LoadedRide],
        settings: RideSettings,
        timeZone: TimeZone = .current,
        to url: URL
    ) throws {
        let archive = try LogArchive(url: url, settings: settings, timeZone: timeZone)
        for ride in rides { try archive.add(ride) }
        try archive.finish()
    }

    /// The whole log of `library` as a ZIP file at `url`, loading one ride at a time.
    public static func writeLogZip(
        of library: any RideLibrary,
        settings: RideSettings,
        timeZone: TimeZone = .current,
        to url: URL
    ) async throws {
        let archive = try LogArchive(url: url, settings: settings, timeZone: timeZone)
        for document in library.rides {
            try Task.checkCancellation()
            if let ride = await library.load(document.id) { try archive.add(ride) }
        }
        try archive.finish()
    }

    /// One line per ride under ``summaryHeader``.
    public static func summaryCsv(
        _ rides: [LoadedRide],
        settings: RideSettings,
        timeZone: TimeZone = .current
    ) -> String {
        summaryHeader + "\n" + rides.map { summaryLine($0, settings: settings, timeZone: timeZone) }.joined()
    }

    private static func summaryLine(_ loaded: LoadedRide, settings: RideSettings, timeZone: TimeZone) -> String {
        let ride = loaded.document
        let track = trimmed(loaded, settings: settings)
        let summary = RideSummarizer.summarize(track.segments)
        var cells: [String] = [ride.id]
        cells.append(CsvWriter.cell(title(of: ride, startMillis: startMillis(of: track), in: timeZone)))
        cells.append(CsvWriter.cell(ride.vehicleName ?? ""))
        if let summary {
            cells.append(ExportFormat.time(summary.startMillis))
            cells.append(ExportFormat.time(summary.endMillis))
            cells.append(ExportFormat.twoDecimals(summary.distanceMeters))
            cells.append(String(summary.durationMillis / 1_000))
            cells.append(String(summary.movingMillis / 1_000))
        } else {
            cells += [String](repeating: "", count: 5)
        }
        cells.append(CsvWriter.decimals(summary?.averageMovingSpeedMps))
        cells.append(CsvWriter.decimals(summary?.maxSpeedMps))
        cells.append(CsvWriter.decimals(summary?.elevation.gainMeters))
        cells.append(CsvWriter.decimals(summary?.elevation.lossMeters))
        cells.append(String(ride.favorite))
        return cells.joined(separator: ",") + "\n"
    }

    /// The ZIP of the log while it is being written.
    private final class LogArchive {
        private let zip: ZipFileWriter
        private let settings: RideSettings
        private let timeZone: TimeZone
        private var usedNames: Set<String> = []
        private var csv = summaryHeader + "\n"

        init(url: URL, settings: RideSettings, timeZone: TimeZone) throws {
            zip = try ZipFileWriter(url: url, modified: Date(), timeZone: timeZone)
            self.settings = settings
            self.timeZone = timeZone
        }

        func add(_ ride: LoadedRide) throws {
            let base = baseName(for: ride, track: trimmed(ride, settings: settings), in: timeZone)
            var name = "\(base).gpx"
            var n = 2
            while !usedNames.insert(name).inserted {
                name = "\(base) (\(n)).gpx"
                n += 1
            }
            let gpx = write(ride, format: .gpx, settings: settings, timeZone: timeZone)
            try zip.add(name: name, contents: Data(gpx.utf8))
            csv += summaryLine(ride, settings: settings, timeZone: timeZone)
        }

        func finish() throws {
            try zip.add(name: "rides.csv", contents: Data(csv.utf8))
            try zip.finish()
        }
    }

    private static func baseName(for ride: LoadedRide, track: ExportableTrack, in timeZone: TimeZone) -> String {
        let start = startMillis(of: track)
        let title = safe(ride.document.title ?? "")
        let suffix = title.isEmpty ? ExportFormat.clock(start, in: timeZone, separator: "-") : title
        return "\(ExportFormat.day(start, in: timeZone)) \(suffix)"
    }

    private static func startMillis(of track: ExportableTrack) -> Int64 {
        track.segments.first?.first?.timeMillis ?? 0
    }

    /// The name a ride is exported under: its title, or its exported start in the rider's zone.
    private static func title(of ride: RideDocument, startMillis: Int64, in timeZone: TimeZone) -> String {
        if let title = ride.title, !title.isBlank { return title }
        let day = ExportFormat.day(startMillis, in: timeZone)
        return "\(day) \(ExportFormat.clock(startMillis, in: timeZone, separator: ":"))"
    }

    private static func properties(
        _ ride: RideDocument,
        _ summary: RideSummary?
    ) -> [(key: String, value: GeoJsonValue)] {
        var out: [(key: String, value: GeoJsonValue)] = []
        if let vehicle = ride.vehicleName { out.append(("vehicle", .text(vehicle))) }
        guard let summary else { return out }
        out.append(("distanceMeters", .number(summary.distanceMeters)))
        out.append(("durationSeconds", .integer(summary.durationMillis / 1_000)))
        out.append(("movingSeconds", .integer(summary.movingMillis / 1_000)))
        if let speed = summary.averageMovingSpeedMps { out.append(("averageMovingSpeedMps", .number(speed))) }
        if let speed = summary.maxSpeedMps { out.append(("maxSpeedMps", .number(speed))) }
        return out
    }

    /// `text` without what a file system refuses, single-spaced, at most 80 characters.
    private static func safe(_ text: String) -> String {
        let refused: Set<Unicode.Scalar> = ["\\", "/", ":", "*", "?", "\"", "<", ">", "|"]
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            out.append(refused.contains(scalar) || scalar.value < 0x20 ? " " : scalar)
        }
        let words = String(out).split(separator: " ").joined(separator: " ")
        return String(words.trimmingCharacters(in: .whitespaces).prefix(80))
    }
}
