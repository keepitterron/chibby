// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class SabModeRetryTests: XCTestCase {

    /// The BTU as the retry sees it: the mode as state, and every mode notification as an event.
    private final class Cluster: @unchecked Sendable {
        let state = Locked(DashboardMode.huMode)
        let requestCount = Locked(0)
        let assumedCount = Locked(0)
        let order = Locked<[String]>([])
        let retry: SabModeRetry

        init(retry: SabModeRetry) {
            self.retry = retry
        }

        var mode: DashboardMode { state.value }
        var requests: Int { requestCount.value }
        var assumed: Int { assumedCount.value }

        func notify(_ mode: DashboardMode) {
            state.value = mode
            retry.modeNotified(mode)
        }
    }

    private let clock = ManualClock()

    private func cluster() -> Cluster {
        Cluster(retry: SabModeRetry(timeout: .seconds(5), clock: clock))
    }

    private func open(
        _ cluster: Cluster,
        _ fallbacks: SabModeFallbacks = SabModeFallbacks(),
        onRequest: @escaping @Sendable () -> Void = {}
    ) async {
        try? await cluster.retry.requestUntilGranted(
            mode: { cluster.mode },
            fallbacks: fallbacks,
            request: {
                cluster.requestCount.mutate { $0 += 1 }
                onRequest()
            },
            assumeGranted: { cluster.assumedCount.mutate { $0 += 1 } }
        )
    }

    // MARK: Both fallbacks off: the plain 5 s retry

    func testOpeningGrantImmediatelyFollowedByHuPreventsRetry() async {
        let cluster = cluster()
        await open(cluster) {
            cluster.notify(.sabMode)
            cluster.notify(.huMode)
        }
        await clock.advance(by: .seconds(6))
        XCTAssertEqual(1, cluster.requests)
    }

    func testShouldWriteTheOpeningRequestBeforeReturning() async {
        let cluster = cluster()

        await open(cluster)

        XCTAssertEqual(1, cluster.requests, "The opening request is written inline, not scheduled")
    }

    func testShouldRequestAgainExactlyOnceWhenNo0x09ArrivesWithinTheTimeout() async {
        let cluster = cluster()

        await open(cluster)

        await clock.advance(by: .seconds(4))
        XCTAssertEqual(1, cluster.requests, "Must not request again before the timeout elapses")

        await clock.advance(by: .seconds(2))
        await eventually { cluster.requests == 2 }

        await clock.advance(by: .seconds(60))
        XCTAssertEqual(2, cluster.requests, "The second request is the last one: no loop")
        XCTAssertEqual(0, cluster.assumed, "Nothing is assumed unless the rider opted in")
        XCTAssertFalse(cluster.retry.isWindowOpen)
    }

    func testShouldNotRequestAgainWhenTheClusterGrantsSabModeBeforeTheTimeout() async {
        let cluster = cluster()

        await open(cluster)

        await clock.advance(by: .seconds(1))
        cluster.notify(.sabMode)
        await clock.advance(by: .seconds(10))

        XCTAssertEqual(1, cluster.requests, "A granted handover needs no second request")
    }

    func testShouldNotRequestAgainWhenTheClusterGrantedAndTheRiderTookItBackBeforeTheTimeout() async {
        let cluster = cluster()

        await open(cluster)

        await clock.advance(by: .seconds(1))
        cluster.notify(.sabMode)
        await settle()
        cluster.notify(.huMode)
        await clock.advance(by: .seconds(10))

        XCTAssertEqual(1, cluster.requests, "Going back to HU mode is the rider's call, never re-requested")
    }

    func testShouldIgnoreHuModeNotificationsWhenTheReRequestIsOff() async {
        let cluster = cluster()

        await open(cluster)
        for _ in 0..<3 {
            await clock.advance(by: .seconds(1))
            cluster.notify(.huMode)
        }
        await clock.advance(by: .seconds(60))
        await eventually { cluster.requests == 2 }
        await settle()

        XCTAssertEqual(2, cluster.requests, "Only the opening request and the one at the timeout")
    }

    // MARK: Re-request on HU mode

    func testShouldRequestAgainOnAHuModeNotificationBeforeTheFirstGrant() async {
        let cluster = cluster()

        await open(cluster, SabModeFallbacks(rerequestOnHuMode: true))
        await clock.advance(by: .milliseconds(100))
        cluster.notify(.huMode)

        await eventually { cluster.requests == 2 }
        await settle()
        XCTAssertEqual(2, cluster.requests, "The HU mode notification asks again, without waiting for the timeout")
    }

    /// On the bike the HU mode lands 3 to 37 ms after the 0x0A is written and before its Receipt,
    /// so it arrives while the opening request is still in flight.
    func testShouldNotMissAHuModeNotificationThatArrivesWhileTheOpeningRequestIsInFlight() async {
        let cluster = cluster()
        let first = Locked(true)

        await open(cluster, SabModeFallbacks(rerequestOnHuMode: true)) {
            if first.mutate({ value in defer { value = false }; return value }) {
                cluster.notify(.huMode)
            }
        }

        await eventually { cluster.requests == 2 }
        await settle()
        XCTAssertEqual(2, cluster.requests)
    }

    func testShouldNotRequestOnHuModeOnceTheClusterHasGranted() async {
        let cluster = cluster()

        await open(cluster, SabModeFallbacks(rerequestOnHuMode: true))
        await clock.advance(by: .seconds(1))
        cluster.notify(.sabMode)
        await settle()
        for _ in 0..<3 {
            await clock.advance(by: .seconds(1))
            cluster.notify(.huMode)
            await settle()
        }
        await clock.advance(by: .seconds(60))

        XCTAssertEqual(1, cluster.requests, "After the first grant HU mode is the rider's call")
    }

    func testShouldStopListeningToHuModeAfterTheTimeout() async {
        let cluster = cluster()

        await open(cluster, SabModeFallbacks(rerequestOnHuMode: true))
        await clock.advance(by: .seconds(6))
        await eventually { cluster.requests == 2 }
        XCTAssertEqual(2, cluster.requests, "Opening request plus the one at the timeout")

        for _ in 0..<5 {
            await clock.advance(by: .seconds(2))
            cluster.notify(.huMode)
            await settle()
        }

        XCTAssertEqual(2, cluster.requests, "The window closed with the timeout")
    }

    /// A BTU that answers every 0x0A with a HU mode would otherwise be asked as fast as the link
    /// can carry the round trip.
    func testShouldSpaceReRequestsSoABtuThatEchoesHuModeCannotCauseAWriteStorm() async {
        let cluster = cluster()

        await open(cluster, SabModeFallbacks(rerequestOnHuMode: true)) { cluster.notify(.huMode) }
        await eventually { cluster.requests == 2 }
        await settle()
        XCTAssertEqual(2, cluster.requests, "The first HU mode is answered at once")

        await clock.advance(by: .milliseconds(900))
        XCTAssertEqual(2, cluster.requests, "The next one waits for the spacing")

        await clock.advance(by: .milliseconds(200))
        await eventually { cluster.requests == 3 }

        await clock.advance(by: .seconds(60))
        await eventually { cluster.requests == 7 }
        await settle()
        XCTAssertEqual(
            7,
            cluster.requests,
            "Opening, five spaced re-requests inside the 5 s window, and the one at the timeout"
        )
    }

    // MARK: Projecting without the grant

    func testShouldAssumeTheGrantAfterTheTimeoutRequestWhenOptedIn() async {
        let cluster = cluster()
        let order = cluster.order

        try? await cluster.retry.requestUntilGranted(
            mode: { cluster.mode },
            fallbacks: SabModeFallbacks(projectWithoutGrant: true),
            request: { order.mutate { $0.append("request") } },
            assumeGranted: { order.mutate { $0.append("assume") } }
        )
        await clock.advance(by: .seconds(4))
        XCTAssertEqual(["request"], order.value)

        await clock.advance(by: .seconds(2))
        await eventually { order.value.count == 3 }

        XCTAssertEqual(["request", "request", "assume"], order.value, "Ask once more first, then project as if granted")
    }

    func testShouldNotAssumeTheGrantWhenTheClusterGrantedInTime() async {
        let cluster = cluster()

        await open(cluster, SabModeFallbacks(projectWithoutGrant: true))
        await clock.advance(by: .seconds(1))
        cluster.notify(.sabMode)
        await clock.advance(by: .seconds(60))

        XCTAssertEqual(0, cluster.assumed)
    }

    // MARK: Driven by tick

    /// A suspended process runs no timer: the first tick after the deadline writes the request the
    /// timer would have written, once.
    func testATickAfterTheDeadlineWritesTheTimeoutRequestOnce() async {
        let cluster = cluster()
        await open(cluster)

        clock.skip(by: .seconds(4))
        cluster.retry.tick()
        await settle()
        XCTAssertEqual(1, cluster.requests, "Not due yet")

        clock.skip(by: .seconds(7))
        cluster.retry.tick()
        await eventually { cluster.requests == 2 }
        cluster.retry.tick()
        await clock.advance(by: .seconds(1))

        XCTAssertEqual(2, cluster.requests)
        XCTAssertEqual(0, clock.pendingTimerCount, "Closing the window cancels its timer")
    }

    func testAFailedOpeningRequestIsRethrownAndLeavesNoWindow() async {
        struct Unreachable: Error {}
        let retry = SabModeRetry(clock: clock)

        do {
            try await retry.requestUntilGranted(
                mode: { .huMode },
                fallbacks: SabModeFallbacks(),
                request: { throw Unreachable() },
                assumeGranted: {}
            )
            XCTFail("Expected the opening request's error")
        } catch {
            XCTAssertTrue(error is Unreachable)
        }
        XCTAssertFalse(retry.isWindowOpen)
        XCTAssertEqual(0, clock.pendingTimerCount)
    }
}
