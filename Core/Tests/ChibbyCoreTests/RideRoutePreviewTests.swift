// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideRoutePreviewTests: XCTestCase {

    func testEncodesThePublishedPolylineExample() {
        let points = [
            LatLon(latitude: 38.5, longitude: -120.2),
            LatLon(latitude: 40.7, longitude: -120.95),
            LatLon(latitude: 43.252, longitude: -126.453),
        ]
        XCTAssertEqual(RoutePreview.encode(points), "_p~iF~ps|U_ulLnnqC_mqNvxq`@")
    }

    func testDecodesWhatItEncodes() {
        let points = [
            LatLon(latitude: 42.5, longitude: -8.8),
            LatLon(latitude: 42.50001, longitude: -8.79),
            LatLon(latitude: 42.509, longitude: -8.79),
        ]
        XCTAssertEqual(RoutePreview.decode(RoutePreview.encode(points)), points)
    }

    func testADamagedPolylineGivesThePointsBeforeTheDamage() {
        let first = [LatLon(latitude: 38.5, longitude: -120.2)]
        XCTAssertEqual(RoutePreview.decode("_p~iF~ps|U_ulL"), first)
        XCTAssertEqual(RoutePreview.decode("_p~iF~ps|U_ul"), first)
        XCTAssertEqual(RoutePreview.decode("_p~iF~ps|U !"), first)
        XCTAssertEqual(RoutePreview.decode(String(repeating: "~", count: 40)), [])
    }

    func testAStraightLineSimplifiesToItsEnds() {
        let line = (0...99).map { east(rideOrigin, Double($0) * 10) }
        XCTAssertEqual(RoutePreview.simplify(line), [line[0], line[99]])
    }

    func testAWindingRouteKeepsAtMostSixtyFourPointsAndBothEnds() {
        let winding = (0...499).map {
            offset(rideOrigin, north: $0 % 2 == 0 ? 0 : 30 + Double($0), east: Double($0) * 20)
        }
        let simplified = RoutePreview.simplify(winding)

        XCTAssertLessThanOrEqual(simplified.count, 64)
        XCTAssertEqual(simplified.first, winding.first)
        XCTAssertEqual(simplified.last, winding.last)
    }
}
