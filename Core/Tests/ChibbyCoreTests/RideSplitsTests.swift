// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideSplitsTests: XCTestCase {

    private func straight(_ meters: Int, altitude: ((Int) -> Double)? = nil) -> [Fix] {
        (0...meters / 10).map { fixAt($0, east(rideOrigin, Double($0) * 10), speed: 10, altitude: altitude?($0)) }
    }

    func testTwoAndAHalfKilometresAreTwoFullSplitsAndAHalfOne() {
        let splits = Splits.of([straight(2_500)])

        XCTAssertEqual(splits.map(\.index), [1, 2, 3])
        XCTAssertEqual(splits.map { $0.distanceMeters.rounded() }, [1_000, 1_000, 500])
        XCTAssertEqual(splits.map { (Double($0.durationMillis) / 1_000).rounded() }, [100, 100, 50])
    }

    func testASplitKnowsTheMomentItEnded() {
        let ends = Splits.of([straight(2_500)]).map { (Double($0.endMillis - rideT0) / 1_000).rounded() }
        XCTAssertEqual(ends, [100, 200, 250])
    }

    func testASplitCarriesItsElevationChange() {
        let splits = Splits.of([straight(2_000) { Double($0) * 0.5 }])

        XCTAssertEqual(try XCTUnwrap(splits[0].elevationDeltaMeters), 50, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(splits[1].elevationDeltaMeters), 50, accuracy: 0.01)
    }

    func testWithoutAltitudeASplitHasNoElevation() {
        XCTAssertNil(Splits.of([straight(1_500)])[0].elevationDeltaMeters)
    }

    func testTheTimeWithTheIgnitionOffIsNotInAnySplit() {
        let second = straight(500).map { $0.with { $0.timeMillis += 3_600_000 } }

        let splits = Splits.of([straight(500), second])

        XCTAssertEqual(splits.count, 1)
        XCTAssertEqual(splits[0].distanceMeters, 1_000, accuracy: 0.01)
        XCTAssertEqual(Double(splits[0].durationMillis), 100_000, accuracy: 1)
    }
}
