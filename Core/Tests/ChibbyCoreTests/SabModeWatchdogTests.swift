// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class SabModeWatchdogTests: XCTestCase {

    private let clock = ManualClock()
    private let mode = Locked(DashboardMode.huMode)
    private let reports = Locked(0)

    /// Moves the mode the way the dispatcher does, and tells the watchdog.
    private func notify(_ notified: DashboardMode, _ watchdog: SabModeWatchdog) {
        mode.value = notified
        watchdog.modeNotified(notified)
    }

    private func start(_ watchdog: SabModeWatchdog) async -> SabModeWatchdog.Wait {
        let mode = self.mode
        let reports = self.reports
        return await watchdog.start(mode: { mode.value }) { reports.mutate { $0 += 1 } }
    }

    func testShouldReportWhenModeStaysInHuModeAfterTheTimeout() async {
        let watchdog = SabModeWatchdog(timeout: .seconds(10), clock: clock)

        let wait = await start(watchdog)

        await clock.advance(by: .seconds(9))
        XCTAssertEqual(0, reports.value, "Must not report before the timeout elapses")

        await clock.advance(by: .seconds(2))
        XCTAssertEqual(1, reports.value, "Must report exactly once once the timeout elapsed")
        XCTAssertFalse(wait.isActive)

        await clock.advance(by: .seconds(60))
        watchdog.tick()
        XCTAssertEqual(1, reports.value)
    }

    func testShouldStaySilentWhenClusterGrantsSabModeBeforeTheTimeout() async {
        let watchdog = SabModeWatchdog(timeout: .seconds(10), clock: clock)

        let wait = await start(watchdog)

        await clock.advance(by: .seconds(3))
        notify(.sabMode, watchdog)
        await clock.advance(by: .seconds(20))

        XCTAssertEqual(0, reports.value, "A granted handover must silence the watchdog")
        XCTAssertFalse(wait.isActive)
    }

    /// The question is whether the cluster granted, not where the mode happens to sit at the
    /// deadline.
    func testShouldStaySilentWhenTheRiderGoesBackToHuModeAfterAGrant() async {
        let watchdog = SabModeWatchdog(timeout: .seconds(10), clock: clock)

        _ = await start(watchdog)

        await clock.advance(by: .seconds(1))
        notify(.sabMode, watchdog)
        await clock.advance(by: .seconds(1))
        notify(.huMode, watchdog)
        await clock.advance(by: .seconds(20))

        XCTAssertEqual(0, reports.value, "A grant seen during the wait is a grant, whatever the mode is afterwards")
    }

    /// Read at each start: a change applies to the next request, never to a wait already running.
    func testShouldReadTheTimeoutAtEachStart() async {
        let chosen = Locked(Duration.seconds(10))
        let reads = Locked(0)
        let watchdog = SabModeWatchdog(
            timeout: {
                reads.mutate { $0 += 1 }
                return chosen.value
            },
            clock: clock
        )

        let first = await start(watchdog)
        chosen.value = .seconds(20)
        await clock.advance(by: .seconds(10))
        XCTAssertEqual(1, reports.value, "A wait already running keeps the timeout it started with")

        let second = await start(watchdog)
        await clock.advance(by: .seconds(19))
        XCTAssertEqual(1, reports.value, "The next request waits the new timeout")
        await clock.advance(by: .seconds(2))
        XCTAssertEqual(2, reports.value)
        XCTAssertEqual(2, reads.value)

        first.cancel()
        second.cancel()
    }

    /// A suspended process runs no timer: the first tick after the deadline reports.
    func testATickAfterTheDeadlineReportsOnce() async {
        let watchdog = SabModeWatchdog(timeout: .seconds(10), clock: clock)
        _ = await start(watchdog)

        clock.skip(by: .seconds(9))
        watchdog.tick()
        XCTAssertEqual(0, reports.value)

        clock.skip(by: .seconds(30))
        watchdog.tick()
        watchdog.tick()
        XCTAssertEqual(1, reports.value)
        XCTAssertEqual(0, clock.pendingTimerCount)
    }

    func testStaysSilentWhenTheSessionHadAlreadyBeenGranted() async {
        let watchdog = SabModeWatchdog(timeout: .seconds(10), clock: clock)
        let reports = self.reports
        _ = await watchdog.start(mode: { .huMode }, hasGranted: { true }) { reports.mutate { $0 += 1 } }

        await clock.advance(by: .seconds(11))

        XCTAssertEqual(0, reports.value)
    }

    func testACancelledWaitStaysSilent() async {
        let watchdog = SabModeWatchdog(timeout: .seconds(10), clock: clock)
        let wait = await start(watchdog)

        wait.cancel()
        await clock.advance(by: .seconds(11))

        XCTAssertEqual(0, reports.value)
        XCTAssertEqual(0, clock.pendingTimerCount)
    }
}
