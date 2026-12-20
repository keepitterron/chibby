// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class InputDispatcherTests: XCTestCase {

    private func dispatcher(_ dash: FakeDash = FakeDash(), clock: ManualClock = ManualClock()) -> InputDispatcher {
        InputDispatcher(gateway: makeGateway(dash, clock: clock))
    }

    func testButtonNotificationEmitsButtonPressedEvent() async {
        let dispatcher = dispatcher()
        var events = dispatcher.events().makeAsyncIterator()

        // Physical button press on the handlebar (SELECT = 0x04).
        dispatcher.receive(functionNotification: Data([0x04]))

        let event = await events.next()
        XCTAssertEqual(.buttonPressed(.select), event)
    }

    func testShouldWriteTwoByteFrameWhenRequestingSabMode() async throws {
        let dash = FakeDash()
        dash.reply(.receipt(status: 0x00))
        let dispatcher = dispatcher(dash)

        try await dispatcher.requestSabMode(requestId: 0x05)

        XCTAssertEqual([Data([0x0A, 0x05])], dash.writes)
    }

    /// The order measured on HCI: the BTU pushes its current mode 12-15 ms after the CCCD is
    /// written, which lands while REQUEST_SAB_MODE is already in flight; then the Receipt; then the
    /// 0x09 verdict.
    func testModePushedOnSubscriptionIsDeliveredWhileSabRequestIsInFlight() async throws {
        let dash = FakeDash()
        dash.reply(.silent)
        let dispatcher = dispatcher(dash)
        var events = dispatcher.events().makeAsyncIterator()

        let request = Task { try await dispatcher.requestSabMode(requestId: 0x01) }
        await eventually { dash.writes.count == 1 }

        dispatcher.receive(functionNotification: Data([0x0A]))
        let pushed = await events.next()
        XCTAssertEqual(.modeChanged(.huMode), pushed)
        XCTAssertEqual(.huMode, dispatcher.currentMode)

        dash.notify([0x0A, 0x01, 0x00])
        try await request.value
        XCTAssertEqual(.huMode, dispatcher.currentMode, "The Receipt is not the verdict")

        dispatcher.receive(functionNotification: Data([0x09]))
        let verdict = await events.next()
        XCTAssertEqual(.modeChanged(.sabMode), verdict)
        XCTAssertEqual(.sabMode, dispatcher.currentMode)
    }

    func testShouldEnterSabModeWhenNotificationNineArrives() {
        let dispatcher = dispatcher()
        XCTAssertEqual(.huMode, dispatcher.currentMode)

        dispatcher.receive(functionNotification: Data([0x09]))

        XCTAssertEqual(.sabMode, dispatcher.currentMode)
    }

    func testShouldLeaveSabModeWhenNotificationTenArrives() {
        let dispatcher = dispatcher()
        dispatcher.receive(functionNotification: Data([0x09]))
        XCTAssertEqual(.sabMode, dispatcher.currentMode)

        // The rider switches the cluster back to its own screen (0x0A).
        dispatcher.receive(functionNotification: Data([0x0A]))

        XCTAssertEqual(.huMode, dispatcher.currentMode)
    }

    func testShouldFailWhenSabModeReceiptTimesOut() async {
        let clock = ManualClock()
        let dash = FakeDash()
        dash.reply(.silent)
        let dispatcher = dispatcher(dash, clock: clock)

        let request = Task { try await dispatcher.requestSabMode(requestId: 0x05) }
        await eventually { clock.pendingTimerCount == 1 }
        await clock.advance(by: .seconds(2))

        let failure = await failure(of: request)
        XCTAssertTrue(failure is ProjectionTimeoutError, "Expected ProjectionTimeoutError but got \(String(describing: failure))")
    }

    func testShouldSucceedWhenSabModeReceiptStatusIsSuccess() async throws {
        let dash = FakeDash()
        dash.reply { payload in .receipt(status: 0x01) } // Canonical Honda BTU SUCCESS status = 0x01
        let dispatcher = dispatcher(dash)

        try await dispatcher.requestSabMode(requestId: 0x05)
    }

    func testShouldFailWhenSabModeReceiptStatusIsRejected() async {
        let dash = FakeDash()
        dash.reply(.receipt(status: 0x0B)) // INVALID_COMMAND
        let dispatcher = dispatcher(dash)

        do {
            try await dispatcher.requestSabMode(requestId: 0x05)
            XCTFail("Expected failure on SAB_MODE rejected receipt status")
        } catch let rejected as ProjectionRejectedError {
            XCTAssertEqual(0x0B, rejected.status)
        } catch {
            XCTFail("Expected ProjectionRejectedError but got \(error)")
        }
    }

    func testShouldNotEnterSabModeOnReceiptAloneWithoutModeNotification() async throws {
        let dash = FakeDash()
        dash.reply(.receipt(status: 0x01))
        let dispatcher = dispatcher(dash)

        try await dispatcher.requestSabMode(requestId: 0x05)

        XCTAssertEqual(
            .huMode,
            dispatcher.currentMode,
            "A Receipt only acknowledges the command; only a 0x09 notification grants the screen"
        )
    }

    func testShouldResetModeToHuModeSoAReconnectDoesNotInheritSabMode() {
        let dispatcher = dispatcher()
        dispatcher.receive(functionNotification: Data([0x09]))
        XCTAssertEqual(.sabMode, dispatcher.currentMode)

        // Session over: dropping screen ownership, otherwise the next connection would skip the
        // watchdog against a cluster that granted nothing this session.
        dispatcher.reset()

        XCTAssertEqual(.huMode, dispatcher.currentMode)
    }

    func testShouldEnterSabModeOnlyAfterModeNotificationFollowingAcceptedReceipt() async throws {
        let dash = FakeDash()
        dash.reply(.receipt(status: 0x01))
        let dispatcher = dispatcher(dash)

        try await dispatcher.requestSabMode(requestId: 0x05)
        XCTAssertEqual(.huMode, dispatcher.currentMode)

        dispatcher.receive(functionNotification: Data([0x09]))

        XCTAssertEqual(.sabMode, dispatcher.currentMode)
    }

    // MARK: Screen grant: the mode the BTU reported, plus the one assumption the rider can opt into

    func testTheScreenGrantFollowsTheModeNotifications() {
        let dispatcher = dispatcher()
        XCTAssertEqual(.none, dispatcher.screenGrant)

        dispatcher.receive(functionNotification: Data([0x09]))
        XCTAssertEqual(.confirmed, dispatcher.screenGrant)

        dispatcher.receive(functionNotification: Data([0x0A]))
        XCTAssertEqual(.none, dispatcher.screenGrant)
    }

    func testAssumingTheGrantNeverChangesTheModeTheBtuReported() {
        let dispatcher = dispatcher()

        XCTAssertTrue(dispatcher.assumeSabMode())

        XCTAssertEqual(.assumed, dispatcher.screenGrant)
        XCTAssertEqual(.huMode, dispatcher.currentMode, "Only a 0x09 changes the mode")
    }

    func testAReal0x09ConfirmsAnAssumedGrant() {
        let dispatcher = dispatcher()
        _ = dispatcher.assumeSabMode()

        dispatcher.receive(functionNotification: Data([0x09]))

        XCTAssertEqual(.confirmed, dispatcher.screenGrant)
        XCTAssertEqual(.sabMode, dispatcher.currentMode)
    }

    /// The assumption is made against a BTU that has been saying HU mode all along, and it may say
    /// it once more in answer to the request written at the timeout. That tells nothing new.
    func testAHuModeNotificationDoesNotRevokeAnAssumedGrant() {
        let dispatcher = dispatcher()
        _ = dispatcher.assumeSabMode()

        dispatcher.receive(functionNotification: Data([0x0A]))

        XCTAssertEqual(.assumed, dispatcher.screenGrant)
    }

    func testAHuModeAfterTheRealGrantEndsItEvenIfItWasAssumedFirst() {
        let dispatcher = dispatcher()
        _ = dispatcher.assumeSabMode()
        dispatcher.receive(functionNotification: Data([0x09]))

        dispatcher.receive(functionNotification: Data([0x0A]))

        XCTAssertEqual(.none, dispatcher.screenGrant, "Returning to HU mode is the rider's call")
    }

    func testTheGrantIsNotAssumedOnceTheBtuHasGrantedInThisSession() {
        let dispatcher = dispatcher()
        dispatcher.receive(functionNotification: Data([0x09]))
        dispatcher.receive(functionNotification: Data([0x0A]))

        XCTAssertFalse(dispatcher.assumeSabMode(), "The rider took the screen back: nothing is assumed over that")

        XCTAssertEqual(.none, dispatcher.screenGrant)
    }

    func testResetDropsAnAssumedGrantAndForgetsTheSession() {
        let dispatcher = dispatcher()
        dispatcher.receive(functionNotification: Data([0x09]))
        dispatcher.reset()
        XCTAssertEqual(.none, dispatcher.screenGrant)
        XCTAssertFalse(dispatcher.hasGrantedThisSession)

        XCTAssertTrue(dispatcher.assumeSabMode(), "A new session has seen no grant yet")
        dispatcher.reset()

        XCTAssertEqual(.none, dispatcher.screenGrant)
    }

    func testAModeChangeIsNotAHandlebarPress() {
        let dispatcher = dispatcher()

        let event = dispatcher.receive(functionNotification: Data([0x09]))

        XCTAssertEqual(.modeChanged(.sabMode), event)
    }

    /// Out of range is 0x00 and 0x0B: no event, and the next press still arrives.
    func testAnOutOfRangeByteEmitsNothingAndTheNextPressStillArrives() async {
        let dispatcher = dispatcher()
        let received = StreamLog(dispatcher.events())

        for code: UInt8 in [0x00, 0x0B, 0x04] {
            dispatcher.receive(functionNotification: Data([code]))
        }
        XCTAssertNil(dispatcher.receive(functionNotification: Data()))

        await eventually { received.all.count == 1 }
        await settle()
        XCTAssertEqual([.buttonPressed(.select)], received.all)
        XCTAssertEqual(.huMode, dispatcher.currentMode)
    }

    func testEverySubscriptionSeesEveryEventFromItsStartOn() async {
        let dispatcher = dispatcher()
        let early = StreamLog(dispatcher.events())
        dispatcher.receive(functionNotification: Data([0x01]))
        let late = StreamLog(dispatcher.events())
        dispatcher.receive(functionNotification: Data([0x02]))

        await eventually { early.all.count == 2 && late.all.count == 1 }
        XCTAssertEqual([.buttonPressed(.previous), .buttonPressed(.next)], early.all)
        XCTAssertEqual([.buttonPressed(.next)], late.all, "No replay")

        dispatcher.finish()
        await eventually { early.hasEnded && late.hasEnded }
    }
}
