// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideElevationTests: XCTestCase {

    private func pressure(at altitude: Double) -> Double { 1_013.25 * pow(1 - altitude / 44_330, 5.255) }

    private func fixes(_ seconds: ClosedRange<Int>, step: Double = 10, _ change: (Int, inout Fix) -> Void) -> [Fix] {
        seconds.map { second in
            fixAt(second, east(rideOrigin, Double(second) * step)).with { change(second, &$0) }
        }
    }

    private func setAltitude(_ altitude: Double, msl: Bool = true, on fix: inout Fix) {
        fix.altitudeMeters = altitude
        fix.altitudeIsMsl = msl
    }

    func testGoldenHysteresisCountsOnlyRisesAndDropsPastTheThreshold() {
        let result = Elevation.accumulate([100, 103, 106, 104, 110, 108, 101], threshold: 5)
        XCTAssertEqual(result, GainLoss(gainMeters: 6, lossMeters: 5))
    }

    func testTheShortMedianRemovesASingleSpike() {
        let times = (0...6).map { Int64($0) * 1_000 }
        XCTAssertEqual(
            Elevation.medianOverTime(times, [10, 10, 10, 50, 10, 10, 10]),
            [Double](repeating: 10, count: 7)
        )
    }

    func testAFlatRideWithPressureSwingingBySeveralMetresClimbsNothing() {
        // At 1 Hz, three seconds 4 m up and three back, for four minutes: wind on the phone at speed.
        let stats = Elevation.of(fixes(0...240, step: 20) { second, fix in
            fix.pressureHpa = pressure(at: (second / 3) % 2 == 0 ? 10 : 14)
        })

        XCTAssertEqual(try XCTUnwrap(stats.gainMeters), 0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(stats.lossMeters), 0, accuracy: 1e-9)
    }

    func testARealClimbOfFortyMetresIsStillCounted() {
        let stats = Elevation.of(fixes(0...240, step: 20) { second, fix in
            fix.pressureHpa = pressure(at: 10 + 40 * Double(min(max(second, 60), 180) - 60) / 120)
        })
        XCTAssertEqual(try XCTUnwrap(stats.gainMeters), 40, accuracy: 2)
    }

    func testUsesTheBarometerWhenFourFixesInFiveCarryPressure() {
        let stats = Elevation.of(fixes(0...4) { second, fix in
            setAltitude(50, on: &fix)
            fix.pressureHpa = second == 0 ? nil : 1_000
        })
        XCTAssertEqual(stats.source, .barometer)
    }

    func testUsesTheGnssWhenFewerThanFourFixesInFiveCarryPressure() {
        let stats = Elevation.of(fixes(0...4) { second, fix in
            setAltitude(50, on: &fix)
            fix.pressureHpa = second < 2 ? nil : 1_000
        })
        XCTAssertEqual(stats.source, .gnss)
    }

    func testTheBarometerIsAnchoredToTheGnssSeaLevelAltitudeOfTheFirstMinute() {
        let stats = Elevation.of(fixes(0...9) { _, fix in
            setAltitude(120, on: &fix)
            fix.verticalAccuracyMeters = 5
            fix.pressureHpa = 1_013.25
        })

        XCTAssertEqual(try XCTUnwrap(stats.minMeters), 120, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(stats.maxMeters), 120, accuracy: 1e-6)
    }

    func testTheGnssThresholdIsFiveMetres() {
        let altitudes: [Double] = [100, 100, 104, 104, 104, 104, 104, 100, 100, 100, 100, 100]
        let stats = Elevation.of(fixes(0...11) { second, fix in setAltitude(altitudes[second], on: &fix) })

        XCTAssertEqual(try XCTUnwrap(stats.gainMeters), 0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(stats.lossMeters), 0, accuracy: 1e-9)
    }

    func testWithoutAnyAltitudeThereIsNoElevation() {
        XCTAssertEqual(Elevation.of(fixes(0...4) { _, _ in }), ElevationStats(source: .none))
        XCTAssertEqual(Elevation.of([]), ElevationStats(source: .none))
    }

    /// In Spain the ellipsoid sits ~50 m above sea level: a receiver flipping between both is no climb.
    func testAFlatRideWhoseReceiverFlipsBetweenSeaLevelAndEllipsoidClimbsNothing() {
        let stats = Elevation.of(fixes(0...119) { second, fix in
            let msl = (second / 20) % 2 == 0
            setAltitude(msl ? 20 : 72, msl: msl, on: &fix)
        })

        XCTAssertEqual(try XCTUnwrap(stats.gainMeters), 0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(stats.maxMeters), 20, accuracy: 1e-6)
    }
}
