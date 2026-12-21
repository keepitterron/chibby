// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RidePrivacyTrimmerTests: XCTestCase {

    private let fixes = (0...10).map { fixAt($0 * 10, east(rideOrigin, Double($0) * 120)) }

    /// The positions in ``fixes`` of what is left of `segments`.
    private func indices(_ segments: [[Fix]], trimMeters: Int, zones: [PrivateZone] = []) -> [[Int]] {
        PrivacyTrimmer.trim(segments, trimMeters: trimMeters, zones: zones).segments
            .map { $0.compactMap(fixes.firstIndex) }
    }

    func testTrimmingThreeHundredMetresKeepsIndicesThreeToSeven() {
        XCTAssertEqual(indices([fixes], trimMeters: 300), [[3, 4, 5, 6, 7]])
    }

    func testAPrivateZoneSplitsTheSegmentInTwo() {
        let zone = PrivateZone(latitude: fixes[5].latitude, longitude: fixes[5].longitude, radiusMeters: 100)
        XCTAssertEqual(indices([fixes], trimMeters: 300, zones: [zone]), [[3, 4], [6, 7]])
    }

    func testTheDefaultSettingsExportAllElevenFixes() {
        XCTAssertEqual(indices([fixes], trimMeters: RideSettings().exportTrimMeters), [Array(0...10)])
    }

    func testEachSegmentIsTrimmedAtItsOwnEnds() {
        XCTAssertEqual(indices([fixes, fixes], trimMeters: 300), [[3, 4, 5, 6, 7], [3, 4, 5, 6, 7]])
    }

    func testASegmentLeftEmptyIsDropped() {
        XCTAssertEqual(indices([Array(fixes.prefix(2))], trimMeters: 300), [])
    }

    /// Out and back past the start: the fixes near it are dropped and the line does not cross them.
    func testComingBackPastTheStartSplitsTheSegmentInsteadOfJoiningAcrossIt() {
        let back = (1...20).map { fixAt(100 + $0 * 10, east(rideOrigin, 1_200 - Double($0) * 120)) }

        let track = PrivacyTrimmer.trim([fixes + back], trimMeters: 300, zones: [])

        XCTAssertGreaterThan(track.segments.count, 1)
        for piece in track.segments {
            for (a, b) in zip(piece, piece.dropFirst()) {
                XCTAssertLessThan(GeoMath.haversineMeters(a.position, b.position), 200)
            }
        }
    }
}
