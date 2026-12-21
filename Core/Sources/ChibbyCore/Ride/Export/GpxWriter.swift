// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// GPX 1.1: one `trk`, one `trkseg` per segment. A field the receiver did not report is not written.
public enum GpxWriter {

    public static func write(
        name: String,
        startMillis: Int64,
        track: ExportableTrack,
        waypoints: [Stop] = []
    ) -> String {
        let title = escape(name)
        var out = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Chibby" xmlns="http://www.topografix.com/GPX/1/1" \
        xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v2">
          <metadata>
            <name>\(title)</name>
            <time>\(ExportFormat.time(startMillis))</time>
          </metadata>

        """
        for stop in waypoints {
            out += "  <wpt \(coordinates(stop.latitude, stop.longitude))>\n"
            out += "    <time>\(ExportFormat.time(stop.startMillis))</time>\n"
            out += "    <name>Stop</name>\n"
            out += "  </wpt>\n"
        }
        out += "  <trk>\n"
        out += "    <name>\(title)</name>\n"
        for segment in track.segments {
            out += "    <trkseg>\n"
            for fix in segment { append(fix, to: &out) }
            out += "    </trkseg>\n"
        }
        out += "  </trk>\n"
        out += "</gpx>\n"
        return out
    }

    private static func append(_ fix: Fix, to out: inout String) {
        out += "      <trkpt \(coordinates(fix.latitude, fix.longitude))>\n"
        if let altitude = fix.altitudeMeters {
            out += "        <ele>\(ExportFormat.twoDecimals(altitude))</ele>\n"
        }
        out += "        <time>\(ExportFormat.time(fix.timeMillis))</time>\n"
        if fix.speedMps != nil || fix.bearingDegrees != nil {
            out += "        <extensions><gpxtpx:TrackPointExtension>"
            if let speed = fix.speedMps {
                out += "<gpxtpx:speed>\(ExportFormat.twoDecimals(speed))</gpxtpx:speed>"
            }
            if let bearing = fix.bearingDegrees {
                out += "<gpxtpx:course>\(ExportFormat.twoDecimals(bearing))</gpxtpx:course>"
            }
            out += "</gpxtpx:TrackPointExtension></extensions>\n"
        }
        out += "      </trkpt>\n"
    }

    private static func coordinates(_ latitude: Double, _ longitude: Double) -> String {
        "lat=\"\(ExportFormat.coordinate(latitude))\" lon=\"\(ExportFormat.coordinate(longitude))\""
    }

    static func escape(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": out.append(contentsOf: "&amp;".unicodeScalars)
            case "<": out.append(contentsOf: "&lt;".unicodeScalars)
            case ">": out.append(contentsOf: "&gt;".unicodeScalars)
            case "\"": out.append(contentsOf: "&quot;".unicodeScalars)
            case "'": out.append(contentsOf: "&apos;".unicodeScalars)
            default: if scalar.value >= 0x20 || scalar == "\t" || scalar == "\n" { out.append(scalar) }
            }
        }
        return String(out)
    }
}
