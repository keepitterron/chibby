// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class SessionClockTests: XCTestCase {

    func testAdvanceFiresTimersInDeadlineOrderEachAtItsOwnDeadline() async {
        let clock = ManualClock()
        let start = clock.now
        let fired = Locked<[(String, Duration)]>([])
        clock.schedule(at: start.advanced(by: .seconds(3))) { fired.mutate { $0.append(("three", clock.now - start)) } }
        clock.schedule(at: start.advanced(by: .seconds(1))) { fired.mutate { $0.append(("one", clock.now - start)) } }
        clock.schedule(at: start.advanced(by: .seconds(9))) { fired.mutate { $0.append(("nine", clock.now - start)) } }

        await clock.advance(by: .seconds(5))

        XCTAssertEqual(["one", "three"], fired.value.map(\.0))
        XCTAssertEqual([.seconds(1), .seconds(3)], fired.value.map(\.1))
        XCTAssertEqual(.seconds(5), clock.now - start)
        XCTAssertEqual(1, clock.pendingTimerCount)
    }

    func testATimerScheduledByAFiringTimerFiresInTheSameAdvance() async {
        let clock = ManualClock()
        let ticks = Locked(0)
        @Sendable func every(second: Int) {
            clock.schedule(at: clock.now.advanced(by: .seconds(1))) {
                ticks.mutate { $0 += 1 }
                every(second: second + 1)
            }
        }
        every(second: 0)

        await clock.advance(by: .seconds(5))

        XCTAssertEqual(5, ticks.value)
    }

    func testACancelledTimerNeverFires() async {
        let clock = ManualClock()
        let fired = Locked(false)
        let timer = clock.schedule(at: clock.now.advanced(by: .seconds(1))) { fired.value = true }

        timer.cancel()
        timer.cancel()
        await clock.advance(by: .seconds(2))

        XCTAssertFalse(fired.value)
        XCTAssertEqual(0, clock.pendingTimerCount)
    }

    /// Skipping is a suspended process: time moves, nothing fires until the next advance.
    func testSkipMovesTimeWithoutFiring() async {
        let clock = ManualClock()
        let start = clock.now
        let fired = Locked(false)
        clock.schedule(at: start.advanced(by: .seconds(1))) { fired.value = true }

        clock.skip(by: .seconds(10))
        XCTAssertFalse(fired.value)
        XCTAssertEqual(.seconds(10), clock.now - start)

        await clock.advance(by: .zero)
        XCTAssertTrue(fired.value)
    }

    func testSleepResumesWhenTheClockReachesTheDeadline() async throws {
        let clock = ManualClock()
        let woke = Locked(false)
        let sleeper = Task {
            try await clock.sleep(for: .seconds(2))
            woke.value = true
        }
        await eventually { clock.pendingTimerCount == 1 }

        await clock.advance(by: .seconds(1))
        XCTAssertFalse(woke.value)

        await clock.advance(by: .seconds(1))
        try await sleeper.value
        XCTAssertTrue(woke.value)
    }

    func testACancelledSleepThrowsAndDisarmsItsTimer() async {
        let clock = ManualClock()
        let sleeper = Task { try await clock.sleep(for: .seconds(2)) }
        await eventually { clock.pendingTimerCount == 1 }

        sleeper.cancel()

        let failure = await failure(of: sleeper)
        XCTAssertTrue(failure is CancellationError)
        XCTAssertEqual(0, clock.pendingTimerCount)
    }

    func testSystemClockFiresAScheduledAction() async {
        let clock = SystemClock()
        let fired = Locked(false)
        let cancelledFired = Locked(false)
        clock.schedule(at: clock.now.advanced(by: .milliseconds(2))) { fired.value = true }
        clock.schedule(at: clock.now.advanced(by: .milliseconds(2))) { cancelledFired.value = true }.cancel()

        await eventually { fired.value }
        try? await Task.sleep(nanoseconds: 3_000_000)
        XCTAssertFalse(cancelledFired.value)
    }
}
