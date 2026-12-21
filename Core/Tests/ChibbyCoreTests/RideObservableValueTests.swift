// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class RideObservableValueTests: XCTestCase {

    func testUpdatesStartWithTheCurrentValueAndSkipEqualOnes() async {
        let value = ObservableValue(1)
        let log = StreamLog(value.updates())
        await eventually { log.all == [1] }

        value.value = 1
        value.value = 2
        await eventually { log.all == [1, 2] }
        XCTAssertEqual(value.value, 2)
    }

    func testASlowReaderSeesTheLatestValue() async {
        let value = ObservableValue(1)
        var updates = value.updates().makeAsyncIterator()
        value.value = 2
        value.value = 3

        let first = await updates.next()
        XCTAssertEqual(first, 3)
    }

    func testUpdatesEndWithTheValue() async {
        var value: ObservableValue<Int>? = ObservableValue(1)
        let log = StreamLog(value!.updates())
        value = nil
        await eventually { log.hasEnded }
    }
}
