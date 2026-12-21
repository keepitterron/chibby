// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A property of an exported GeoJSON feature.
public enum GeoJsonValue: Equatable, Sendable {
    case text(String)
    case integer(Int64)
    case number(Double)
}

/// A `FeatureCollection` with one `LineString` per segment, `[lon, lat, ele]` as GeoJSON orders them.
public enum GeoJsonWriter {

    /// - Parameter properties: written on every feature, in this order, after the segment's own.
    public static func write(
        name: String,
        properties: [(key: String, value: GeoJsonValue)],
        track: ExportableTrack
    ) -> String {
        let features = track.segments.enumerated().map { index, segment -> String in
            let coordinates = segment.map { fix -> String in
                let altitude = fix.altitudeMeters.map { ",\($0)" } ?? ""
                return "[\(fix.longitude),\(fix.latitude)\(altitude)]"
            }.joined(separator: ",")
            var own: [(key: String, value: GeoJsonValue)] = [
                ("name", .text(name)),
                ("segment", .integer(Int64(index + 1))),
            ]
            if let first = segment.first, let last = segment.last {
                own.append(("startTime", .text(ExportFormat.time(first.timeMillis))))
                own.append(("endTime", .text(ExportFormat.time(last.timeMillis))))
            }
            let members = (own + properties)
                .map { "\(quoted($0.key)):\(literal($0.value))" }
                .joined(separator: ",")
            return "{\"type\":\"Feature\","
                + "\"geometry\":{\"type\":\"LineString\",\"coordinates\":[\(coordinates)]},"
                + "\"properties\":{\(members)}}"
        }
        return "{\"type\":\"FeatureCollection\",\"features\":[\(features.joined(separator: ","))]}"
    }

    private static func literal(_ value: GeoJsonValue) -> String {
        switch value {
        case .text(let text): return quoted(text)
        case .integer(let number): return String(number)
        case .number(let number): return number.isFinite ? "\(number)" : "null"
        }
    }

    private static func quoted(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }
}

/// One fix per line, SI units, an empty cell for a field the receiver did not report.
public enum CsvWriter {

    public static let header = "segment,time,latitude,longitude,altitude_m,altitude_msl,speed_mps,bearing_deg,"
        + "accuracy_m,vertical_accuracy_m,satellites,pressure_hpa"

    private static let formulaStarts: Set<Unicode.Scalar> = ["=", "+", "-", "@", "\t", "\r"]
    private static let quotedScalars: Set<Unicode.Scalar> = [",", "\"", "\n", "\r"]

    public static func write(_ track: ExportableTrack) -> String {
        var out = header + "\n"
        for (index, segment) in track.segments.enumerated() {
            for fix in segment {
                let cells = [
                    String(index + 1),
                    ExportFormat.time(fix.timeMillis),
                    ExportFormat.coordinate(fix.latitude),
                    ExportFormat.coordinate(fix.longitude),
                    decimals(fix.altitudeMeters),
                    fix.altitudeMeters == nil ? "" : String(fix.altitudeIsMsl),
                    decimals(fix.speedMps),
                    decimals(fix.bearingDegrees),
                    decimals(fix.horizontalAccuracyMeters),
                    decimals(fix.verticalAccuracyMeters),
                    fix.satellites.map(String.init) ?? "",
                    decimals(fix.pressureHpa),
                ]
                out += cells.joined(separator: ",") + "\n"
            }
        }
        return out
    }

    /// A number with two decimals, or an empty cell.
    static func decimals(_ value: Double?) -> String { value.map(ExportFormat.twoDecimals) ?? "" }

    /// A free-text cell, quoted when it carries a comma, a quote or a line break. One that starts like
    /// a formula (`=`, `+`, `-`, `@`, tab or carriage return) gets a leading `'`, so a spreadsheet
    /// shows it instead of running it.
    public static func cell(_ text: String) -> String {
        let isFormula = text.unicodeScalars.first.map(formulaStarts.contains) ?? false
        let safe = isFormula ? "'" + text : text
        guard safe.unicodeScalars.contains(where: quotedScalars.contains) else { return safe }
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
