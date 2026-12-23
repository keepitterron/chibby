// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

/// The session after assignment, end to end against a scripted dash.
final class DashSessionTests: XCTestCase {

    private let clock = ManualClock()

    private func makeSession(_ dash: FakeDash, fallbacks: SabModeFallbacks = SabModeFallbacks()) -> DashSession {
        let session = DashSession(writeControlPoint: dash.write, clock: clock, fallbacks: fallbacks)
        dash.deliver { [weak session] in session?.receive(controlPointNotification: $0) }
        return session
    }

    private func music(playing: Bool = true) -> ProjectionFrame.LiveScreen {
        LiveScreenPresets.music(requestId: 0, header: "Music", title: "Starboy", artist: playing ? "The Weeknd" : "Paused")
    }

    /// A session the dash has granted SAB mode to.
    private func grantedSession(_ dash: FakeDash) async -> DashSession {
        let session = makeSession(dash)
        await session.start()
        session.receive(functionNotification: Data([0x09]))
        return session
    }

    func testRequestGrantWriteReceiptSkipRejectionAndTimeout() async throws {
        let dash = FakeDash()
        let session = makeSession(dash)
        let events = StreamLog(session.events())

        // SAB mode request, written before start returns.
        await session.start()
        XCTAssertEqual([Data([0x0A, 0x01])], dash.writes)
        XCTAssertEqual(.huMode, session.mode)
        XCTAssertEqual(.none, session.screenGrant)

        // A screen asked for before the grant is remembered, not written.
        try await session.show(music())
        await settle()
        XCTAssertEqual(1, dash.writes.count)

        // The dash pushes its current mode, then grants: the remembered screen goes out.
        session.receive(functionNotification: Data([0x0A]))
        session.receive(functionNotification: Data([0x09]))
        await eventually { dash.writes(of: .mysteryBox).count == 1 }
        var expected = music()
        expected.requestId = 2
        XCTAssertEqual(try expected.encode(), dash.writes(of: .mysteryBox).first)
        await eventually { events.all.count == 2 }
        XCTAssertEqual([.modeChanged(.huMode), .modeChanged(.sabMode)], events.all)
        XCTAssertEqual(.sabMode, session.mode)
        XCTAssertEqual(.confirmed, session.screenGrant)
        await eventually { session.renderState.baseFrame != nil }

        // The receipt was matched: the same screen again is not written.
        try await session.show(music())
        XCTAssertEqual(1, dash.writes(of: .mysteryBox).count)

        // A different screen is.
        try await session.show(music(playing: false))
        XCTAssertEqual(2, dash.writes(of: .mysteryBox).count)

        // A rejected receipt surfaces as an error.
        dash.reply { payload in payload[0] == 0x01 ? .receipt(status: 0x0C, errorPosition: 0x04) : .receipt(status: 0x01) }
        do {
            try await session.show(LiveScreenPresets.musicLoading(requestId: 0, header: "Music"))
            XCTFail("Expected the rejection")
        } catch {
            XCTAssertEqual(ProjectionRejectedError(status: 0x0C, errorPosition: 4), error as? ProjectionRejectedError)
        }

        // No receipt within 2 s is a timeout, and frees the wire.
        dash.reply(.silent)
        let silent = Task { try await session.show(LiveScreenPresets.idle(requestId: 0)) }
        await eventually { session.gateway.isAwaitingReceipt }
        await clock.advance(by: .milliseconds(1999))
        XCTAssertTrue(session.gateway.isAwaitingReceipt)
        await clock.advance(by: .milliseconds(1))
        let failure = await failure(of: silent)
        XCTAssertTrue(failure is ProjectionTimeoutError, "got \(String(describing: failure))")

        dash.reply(.receipt(status: 0x01))
        try await session.show(LiveScreenPresets.idle(requestId: 0))
        XCTAssertEqual(5, dash.writes(of: .mysteryBox).count, "A timed-out screen is not believed shown")
    }

    func testRequestsAgainAtFiveSecondsAndReportsTheMissingGrantAtTen() async {
        let dash = FakeDash()
        let session = makeSession(dash)
        let events = StreamLog(session.events())
        await session.start()

        await clock.advance(by: .seconds(5))
        await eventually { dash.requestIds(of: .requestSabMode).count == 2 }
        XCTAssertFalse(events.all.contains(.sabModeNotGranted))

        await clock.advance(by: .seconds(5))
        await eventually { events.all.contains(.sabModeNotGranted) }

        await clock.advance(by: .seconds(60))
        XCTAssertEqual(2, dash.requestIds(of: .requestSabMode).count, "The window closed")
        XCTAssertEqual(1, events.all.filter { $0 == .sabModeNotGranted }.count)
    }

    func testAGrantSilencesTheRetryAndTheWatchdog() async {
        let dash = FakeDash()
        let session = makeSession(dash)
        let events = StreamLog(session.events())
        await session.start()

        await clock.advance(by: .seconds(2))
        session.receive(functionNotification: Data([0x09]))
        await clock.advance(by: .seconds(30))

        XCTAssertEqual(1, dash.requestIds(of: .requestSabMode).count)
        XCTAssertFalse(events.all.contains(.sabModeNotGranted))
    }

    /// Suspended in the background, the process runs no timer; the battery notification's tick
    /// catches up on the retry, the watchdog and the keepalive.
    func testATickAfterASuspensionCatchesUpOnEverythingThatFellDue() async {
        let dash = FakeDash()
        let session = makeSession(dash)
        let events = StreamLog(session.events())
        await session.start()

        clock.skip(by: .seconds(11))
        session.tick()

        await eventually { dash.requestIds(of: .requestSabMode).count == 2 }
        await eventually { events.all.contains(.sabModeNotGranted) }
        await eventually { dash.writes(of: .activeIndicatorsControl).count == 1 }

        session.tick()
        await settle()
        XCTAssertEqual(2, dash.requestIds(of: .requestSabMode).count)
        XCTAssertEqual(1, dash.writes(of: .activeIndicatorsControl).count, "The keepalive is not due again yet")
    }

    func testTheStatusBarIsReassertedEveryFiveSeconds() async {
        let dash = FakeDash()
        let session = await grantedSession(dash)

        await clock.advance(by: .milliseconds(4_900))
        XCTAssertEqual(0, dash.writes(of: .activeIndicatorsControl).count)

        await clock.advance(by: .milliseconds(100))
        await eventually { dash.writes(of: .activeIndicatorsControl).count == 1 }
        let frame = [UInt8](dash.writes(of: .activeIndicatorsControl)[0])
        XCTAssertEqual([0x03, 0x00, 0x00], [frame[0], frame[2], frame[3]])

        session.tick()
        await settle()
        XCTAssertEqual(1, dash.writes(of: .activeIndicatorsControl).count, "A tick in between writes nothing")

        await clock.advance(by: .seconds(5))
        await eventually { dash.writes(of: .activeIndicatorsControl).count == 2 }
    }

    func testIndicatorsAreWrittenOnlyWhenTheMaskChanges() async throws {
        let dash = FakeDash()
        let session = await grantedSession(dash)

        try await session.setIndicators([.music])
        try await session.setIndicators([.music])
        try await session.setIndicator(.phone, enabled: true)

        XCTAssertEqual([0x04, 0x05], dash.writes(of: .activeIndicatorsControl).map { Int($0[3]) })
    }

    func testPopUpsNeedTheGrantAndDismissBackToTheBase() async throws {
        let dash = FakeDash()
        let session = makeSession(dash)
        await session.start()
        let popUp = QueuedPopUp(id: "msg", message: "Alice", icon: .incomingMessage)

        do {
            try await session.showPopUp(popUp)
            XCTFail("Expected screenNotGranted")
        } catch {
            XCTAssertEqual(.screenNotGranted, error as? DashSessionError)
        }

        session.receive(functionNotification: Data([0x09]))
        try await session.show(music())
        try await session.showPopUp(popUp)
        XCTAssertEqual(popUp, session.renderState.activePopUp)
        XCTAssertEqual(1, dash.writes.filter { $0.first == 0x02 && $0.count > 5 }.count)

        try await session.dismissPopUp()
        XCTAssertNil(session.renderState.activePopUp)
        let last = try XCTUnwrap(dash.writes.last)
        XCTAssertEqual([0x02, 0x00, 0x00, 0x00], [last[0], last[2], last[3], last[4]])
    }

    func testButtonPressesBecomeEvents() async {
        let dash = FakeDash()
        let session = await grantedSession(dash)
        let events = StreamLog(session.events())

        session.receive(functionNotification: Data([0x04]))
        session.receive(functionNotification: Data([0x00]))
        session.receive(functionNotification: Data([0x05]))

        await eventually { events.all.count == 2 }
        XCTAssertEqual([.buttonPressed(.select), .buttonPressed(.volumeUp)], events.all)
    }

    /// Back from the bike's own screen, the dash shows nothing of ours: the latest screen asked for
    /// is written again on the grant.
    func testTheLatestScreenIsRepaintedWhenTheDashGrantsAgain() async throws {
        let dash = FakeDash()
        let session = await grantedSession(dash)
        try await session.show(music())
        XCTAssertEqual(1, dash.writes(of: .mysteryBox).count)

        session.receive(functionNotification: Data([0x0A]))
        try await session.show(music(playing: false))
        await settle()
        XCTAssertEqual(1, dash.writes(of: .mysteryBox).count, "Nothing is written while the dash owns the screen")

        session.receive(functionNotification: Data([0x09]))
        await eventually { dash.writes(of: .mysteryBox).count == 2 }
        var paused = music(playing: false)
        paused.requestId = Int(dash.writes(of: .mysteryBox)[1][1])
        XCTAssertEqual(try paused.encode(), dash.writes(of: .mysteryBox)[1])
    }

    func testProjectsWithoutTheGrantAfterTheTimeoutWhenOptedIn() async throws {
        let dash = FakeDash()
        let session = makeSession(dash, fallbacks: SabModeFallbacks(projectWithoutGrant: true))
        await session.start()
        try await session.show(music())

        await clock.advance(by: .seconds(5))
        await eventually { session.screenGrant == .assumed }
        await eventually { dash.writes(of: .mysteryBox).count == 1 }
        XCTAssertEqual(.huMode, session.mode)

        // The real 0x09 confirms it, and the screen is written again in case it was discarded.
        session.receive(functionNotification: Data([0x09]))
        await eventually { dash.writes(of: .mysteryBox).count == 2 }
        XCTAssertEqual(.confirmed, session.screenGrant)
    }

    func testAFailedRepaintIsReported() async throws {
        let dash = FakeDash()
        let session = makeSession(dash)
        let events = StreamLog(session.events())
        await session.start()
        try await session.show(music())
        dash.reply { payload in payload[0] == 0x01 ? .receipt(status: 0x0C, errorPosition: 0x07) : .receipt(status: 0x01) }

        session.receive(functionNotification: Data([0x09]))

        await eventually { events.all.contains { if case .screenWriteFailed = $0 { return true } else { return false } } }
    }

    func testStopEndsTheSession() async throws {
        let dash = FakeDash()
        let session = await grantedSession(dash)
        let events = StreamLog(session.events())
        dash.reply(.silent)
        let inFlight = Task { try await session.show(music()) }
        await eventually { session.gateway.isAwaitingReceipt }

        session.stop()

        let failure = await failure(of: inFlight)
        XCTAssertTrue(failure is CancellationError, "got \(String(describing: failure))")
        await eventually { events.hasEnded }
        XCTAssertEqual(.huMode, session.mode)
        XCTAssertEqual(.none, session.screenGrant)
        XCTAssertTrue(session.renderState.isIdle)

        do {
            try await session.show(music())
            XCTFail("Expected stopped")
        } catch {
            XCTAssertEqual(.stopped, error as? DashSessionError)
        }
        let writes = dash.writes.count
        session.receive(functionNotification: Data([0x09]))
        session.tick()
        await clock.advance(by: .seconds(30))
        XCTAssertEqual(writes, dash.writes.count, "A stopped session writes nothing")
        XCTAssertEqual(.huMode, session.mode)
    }
}
