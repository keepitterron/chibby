// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import ChibbyCore

final class RequestIdGeneratorTests: XCTestCase {

    func testGeneratesMonotonicIncrementingIds() {
        let generator = RequestIdGenerator()
        XCTAssertEqual(1, generator.nextId())
        XCTAssertEqual(2, generator.nextId())
        XCTAssertEqual(3, generator.nextId())
    }

    func testWrapsAroundAtMaxByteValue() {
        let generator = RequestIdGenerator(initialValue: 254)
        XCTAssertEqual(254, generator.nextId())
        XCTAssertEqual(255, generator.nextId())
        XCTAssertEqual(1, generator.nextId()) // Wraps to 1
    }

    func testResetRestartsAtOne() {
        let generator = RequestIdGenerator(initialValue: 100)
        _ = generator.nextId()
        generator.reset()
        XCTAssertEqual(1, generator.nextId())
    }
}
