// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A track that has been through ``PrivacyTrimmer``. Only the trimmer makes one, so a writer cannot
/// be handed raw fixes: every export passes the trim, even at 0 m with no zones.
public struct ExportableTrack: Equatable, Sendable {
    public let segments: [[Fix]]

    fileprivate init(segments: [[Fix]]) {
        self.segments = segments
    }

    public var fixes: [Fix] { segments.flatMap { $0 } }
}

public enum PrivacyTrimmer {

    /// Drops the fixes closer than `trimMeters` in a straight line to the first or the last fix of
    /// their segment, and those inside any of `zones`. Every run of dropped fixes splits the segment,
    /// so no line is drawn across a hidden circle; a piece left empty is dropped.
    public static func trim(_ segments: [[Fix]], trimMeters: Int, zones: [PrivateZone]) -> ExportableTrack {
        let trim = Double(max(trimMeters, 0))
        var out: [[Fix]] = []
        for segment in segments {
            guard let first = segment.first?.position, let last = segment.last?.position else { continue }
            var piece: [Fix] = []
            for fix in segment {
                let nearEnd = trim > 0
                    && (GeoMath.haversineMeters(first, fix.position) < trim
                        || GeoMath.haversineMeters(last, fix.position) < trim)
                let inZone = zones.contains { zone in
                    let center = LatLon(latitude: zone.latitude, longitude: zone.longitude)
                    return GeoMath.haversineMeters(center, fix.position) <= Double(zone.radiusMeters)
                }
                if inZone || nearEnd {
                    if !piece.isEmpty { out.append(piece) }
                    piece = []
                } else {
                    piece.append(fix)
                }
            }
            if !piece.isEmpty { out.append(piece) }
        }
        return ExportableTrack(segments: out)
    }
}
