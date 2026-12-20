// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class ScreenProjectorTests: XCTestCase {

    /// Left button (5 B) plus right button (5 B).
    private let actionBlockBytes = 10

    private func startedProjector(_ dash: FakeDash, clock: ManualClock = ManualClock()) -> DefaultScreenProjector {
        DefaultScreenProjector(requestIdGenerator: RequestIdGenerator(), gateway: makeGateway(dash, clock: clock))
    }

    /// Acknowledges every command with status 0x00.
    private func ackingDash() -> FakeDash {
        let dash = FakeDash()
        dash.reply(.receipt(status: 0x00))
        return dash
    }

    /// Posts `popUp` on a fresh projector and returns the single POP_UP frame that reached the wire.
    private func projectPopUp(_ popUp: QueuedPopUp) async throws -> [UInt8] {
        let dash = ackingDash()
        let projector = startedProjector(dash)
        _ = try await projector.postPopUp(popUp)
        XCTAssertEqual(1, dash.writes.count)
        return [UInt8](dash.writes[0])
    }

    func testEmptyPopupOmitsTextTint() async throws {
        let frame = try await projectPopUp(QueuedPopUp(id: "note", message: "", icon: .incomingMessage))
        // command + requestId + bgColor + icon + iconTint + empty TLV, then both buttons.
        XCTAssertEqual(6 + actionBlockBytes, frame.count)
        XCTAssertEqual(0x00, frame[5], "An empty message is a bare 0x00 length, with no colour byte")
    }

    func testUpdateBaseScreenProjectsLiveFrameWhenInSabMode() async throws {
        let dash = ackingDash()
        let projector = startedProjector(dash)
        let liveFrame = TestFrames.music(requestId: 1, header: "Music", title: "Starboy", artist: "The Weeknd", playing: true)

        _ = try await projector.updateBaseScreen(liveFrame)

        XCTAssertEqual(liveFrame, projector.renderState.baseFrame as? ProjectionFrame.LiveScreen)
        XCTAssertEqual([try liveFrame.encode()], dash.writes)
    }

    func testShouldFailWhenReceiptNeverArrives() async {
        let clock = ManualClock()
        let dash = FakeDash()
        dash.reply(.silent)
        let projector = startedProjector(dash, clock: clock)
        let liveFrame = TestFrames.music(requestId: 1, header: "Music", title: "Starboy", artist: "The Weeknd", playing: true)

        let task = Task { try await projector.updateBaseScreen(liveFrame) }
        await eventually { clock.pendingTimerCount == 1 }
        await clock.advance(by: .seconds(2))

        let failure = await failure(of: task)
        XCTAssertTrue(failure is ProjectionTimeoutError, "Expected ProjectionTimeoutError but got \(String(describing: failure))")
        XCTAssertTrue(projector.renderState.isIdle, "State must remain idle on timeout")
    }

    func testShouldFailAndExposeErrorPositionWhenReceiptStatusIsNotZero() async {
        let dash = FakeDash()
        dash.reply(.receipt(status: 0x0C, errorPosition: 0x04))
        let projector = startedProjector(dash)
        let liveFrame = TestFrames.music(requestId: 1, header: "Music", title: "Starboy", artist: "The Weeknd", playing: true)

        do {
            _ = try await projector.updateBaseScreen(liveFrame)
            XCTFail("Expected failure on rejected receipt")
        } catch let rejected as ProjectionRejectedError {
            XCTAssertEqual(0x0C, rejected.status)
            XCTAssertEqual(4, rejected.errorPosition)
        } catch {
            XCTFail("Expected ProjectionRejectedError but got \(error)")
        }
        XCTAssertTrue(projector.renderState.isIdle, "Render state must remain idle")
    }

    func testPostPopUpAndDismissRestoresBaseScreen() async throws {
        let dash = ackingDash()
        let projector = startedProjector(dash)
        let liveFrame = TestFrames.music(requestId: 1, header: "Music", title: "Starboy", artist: "The Weeknd", playing: true)
        _ = try await projector.updateBaseScreen(liveFrame)

        let popUp = QueuedPopUp(id: "call-1", message: "Incoming Call", icon: .incomingCall, priority: .incomingCall)
        _ = try await projector.postPopUp(popUp)
        XCTAssertEqual(popUp, projector.renderState.activePopUp)

        try await projector.dismissActivePopUp()

        XCTAssertNil(projector.renderState.activePopUp)
        XCTAssertEqual(liveFrame, projector.renderState.baseFrame as? ProjectionFrame.LiveScreen)
        XCTAssertEqual(Data([0x02, 0x02, 0x00, 0x00, 0x00]), dash.writes.last, "DismissModal is POP_UP zeroed after the request id")
    }

    /// One command in flight. A frame handed over while another is waiting for its Receipt joins
    /// the pending queue and is only written once the BTU has acknowledged the one on the wire.
    func testShouldSerializeTwoConcurrentFrames() async throws {
        let dash = FakeDash()
        dash.reply(.silent)
        let projector = startedProjector(dash)
        let first = TestFrames.music(requestId: 10, header: "Music", title: "First", artist: "A", playing: true)
        let second = TestFrames.music(requestId: 20, header: "Music", title: "Second", artist: "B", playing: true)

        let firstTask = Task { try await projector.updateBaseScreen(first) }
        await eventually { dash.writes.count == 1 }
        let secondTask = Task { try await projector.updateBaseScreen(second) }
        await settle()

        XCTAssertEqual([10], dash.requestIds(of: .mysteryBox), "Only the first frame may be on the wire until its Receipt arrives")

        dash.notify([0x01, 10, 0x00])
        await eventually { dash.writes.count == 2 }
        XCTAssertEqual([10, 20], dash.requestIds(of: .mysteryBox), "The queued frame must be written once the first one is acknowledged")

        dash.notify([0x01, 20, 0x00])
        _ = try await firstTask.value
        _ = try await secondTask.value
    }

    /// Frames cancelled while they wait in the queue never reach the wire.
    func testQueuedFramesCancelledBeforeTheirTurnAreNeverWritten() async throws {
        let dash = FakeDash()
        dash.reply(.silent)
        let projector = startedProjector(dash)

        let first = Task { try await projector.updateBaseScreen(TestFrames.idle(requestId: 10)) }
        await eventually { dash.writes.count == 1 }
        let second = Task { try await projector.updateBaseScreen(TestFrames.music(requestId: 11, header: "M", title: "a", artist: "", playing: true)) }
        let third = Task { try await projector.updateBaseScreen(TestFrames.music(requestId: 12, header: "M", title: "b", artist: "", playing: true)) }
        await settle()
        second.cancel()
        third.cancel()
        _ = await second.result
        _ = await third.result

        dash.notify([0x01, 10, 0x00])
        _ = try await first.value
        await settle()

        XCTAssertEqual([10], dash.requestIds(of: .mysteryBox))
    }

    /// The dismiss packet is a projection frame like any other, so it goes through the same queue
    /// and its Receipt is awaited and validated.
    func testShouldFailWhenDismissReceiptNeverArrives() async {
        let clock = ManualClock()
        let dash = FakeDash()
        dash.reply(.silent)
        let projector = startedProjector(dash, clock: clock)

        let task = Task { try await projector.dismissActivePopUp() }
        await eventually { clock.pendingTimerCount == 1 }
        await clock.advance(by: .seconds(2))

        let failure = await failure(of: task)
        XCTAssertTrue(failure is ProjectionTimeoutError, "Expected ProjectionTimeoutError but got \(String(describing: failure))")
    }

    /// ACTIVE_INDICATORS_CONTROL is a fixed 4 byte frame `[0x03, requestId, highByte, bitmask]`,
    /// with highByte 0x00 for a non negative mask.
    func testShouldWriteTheActiveIndicatorsFrame() async throws {
        let dash = ackingDash()
        let projector = startedProjector(dash)

        _ = try await projector.updateActiveIndicators(mask: ActiveIndicator.music.bit | ActiveIndicator.navigation.bit)

        XCTAssertEqual(1, dash.writes.count)
        let frame = [UInt8](dash.writes[0])
        XCTAssertEqual(4, frame.count)
        XCTAssertEqual(0x03, frame[0])
        XCTAssertEqual(0x00, frame[2])
        XCTAssertEqual(0x06, frame[3])
    }

    /// The auto-dismiss belongs to the layer that owns the popup queue and the retained page. A
    /// second timer down here would dismiss the modal behind its back.
    func testShouldNotScheduleItsOwnPopUpAutoDismiss() async throws {
        let clock = ManualClock()
        let dash = ackingDash()
        let projector = startedProjector(dash, clock: clock)

        _ = try await projector.postPopUp(
            QueuedPopUp(id: "incoming-call", message: "Alice", icon: .incomingCall, priority: .incomingCall, duration: .seconds(5))
        )
        await clock.advance(by: .milliseconds(5_001))

        let dismissFrames = dash.writes.filter { $0.count == 5 && $0[0] == 0x02 && $0[4] == 0x00 }
        XCTAssertTrue(dismissFrames.isEmpty, "The projector must not dismiss the modal on its own")
    }

    // MARK: POP_UP action block

    /// A popup that declares nothing special is dismissible on both sides, so both buttons carry
    /// POPUP_CANCEL: only a popup that declares them, such as a call, paints POPUP_HANGUP /
    /// POPUP_ACCEPT.
    func testShouldPaintTheDefaultPopUpActionsAsCancelOnBothSides() async throws {
        let frame = try await projectPopUp(QueuedPopUp(id: "note", message: "Alice", icon: .incomingMessage))

        XCTAssertEqual(22, frame.count, "Both buttons plus text on a 5 byte message")
        let block = Array(frame[(frame.count - actionBlockBytes)...])
        XCTAssertEqual(IconId.popupCancel.id, block[0], "left action icon")
        XCTAssertEqual(ColorId.negative.id, block[1], "left action tint")
        XCTAssertEqual(ColorId.negative.id, block[4], "left action background")
        XCTAssertEqual(IconId.popupCancel.id, block[5], "right action icon")
        XCTAssertEqual(ColorId.positive.id, block[6], "right action tint")
        XCTAssertEqual(ColorId.positive.id, block[9], "right action background")
    }

    /// The action block is only present when the left button is, so a popup with no actions has to
    /// come out 10 bytes shorter, ending on the colour of its text TLV.
    func testShouldOmitTheActionBlockWhenThePopUpDeclaresNoActions() async throws {
        let withActions = try await projectPopUp(QueuedPopUp(id: "note", message: "Alice", icon: .incomingMessage))
        let withoutActions = try await projectPopUp(
            QueuedPopUp(id: "note", message: "Alice", icon: .incomingMessage, leftActionIcon: nil, rightActionIcon: nil)
        )

        XCTAssertEqual(withActions.count - actionBlockBytes, withoutActions.count, "A popup with no actions emits no button block")
        // command + requestId + bgColor + icon + iconTint + TLV("Alice") = 12 bytes.
        XCTAssertEqual(12, withoutActions.count)
        XCTAssertEqual(ColorId.pureWhite.id, withoutActions.last, "The frame must end on the text colour")
    }

    /// The popup declares its buttons and the projector writes them at the end of the frame.
    func testShouldWriteTheActionIconsThePopUpDeclares() async throws {
        let frame = try await projectPopUp(
            QueuedPopUp(id: "call", message: "Alice", icon: .incomingCall, leftActionIcon: .popupHangup, rightActionIcon: .popupAccept)
        )

        let block = Array(frame[(frame.count - actionBlockBytes)...])
        XCTAssertEqual(IconId.popupHangup.id, block[0], "left action icon")
        XCTAssertEqual(IconId.popupAccept.id, block[5], "right action icon")
    }

    // MARK: Identical base frames

    /// A quarter of the base frames on a measured ride were byte for byte the previous one with a
    /// new request id: the cluster already shows it, so writing it again only queues the wire.
    func testShouldNotWriteABaseFrameIdenticalToTheOneTheClusterShows() async throws {
        let dash = ackingDash()
        let projector = startedProjector(dash)

        let first = try await projector.updateBaseScreen(TestFrames.music(requestId: 1, header: "Music", title: "A", artist: "B", playing: true))
        let repeated = try await projector.updateBaseScreen(TestFrames.music(requestId: 2, header: "Music", title: "A", artist: "B", playing: true))

        XCTAssertEqual(1, first.requestId)
        XCTAssertEqual(1, repeated.requestId, "A skipped repeat is not a failure: it answers with the shown Receipt")
        XCTAssertEqual([1], dash.requestIds(of: .mysteryBox))
        XCTAssertEqual(2, projector.renderState.baseFrame?.requestId, "The render state follows the latest frame")
    }

    func testShouldWriteADifferentBaseFrame() async throws {
        let dash = ackingDash()
        let projector = startedProjector(dash)

        _ = try await projector.updateBaseScreen(TestFrames.music(requestId: 1, header: "Music", title: "A", artist: "B", playing: true))
        _ = try await projector.updateBaseScreen(TestFrames.music(requestId: 2, header: "Music", title: "C", artist: "B", playing: true))

        XCTAssertEqual([1, 2], dash.requestIds(of: .mysteryBox))
    }

    /// Back from HU mode the cluster shows nothing of ours, so the same frame has to go out again.
    func testShouldWriteTheSameBaseFrameAgainAfterTheClusterLeftSabMode() async throws {
        let dash = ackingDash()
        let projector = startedProjector(dash)

        _ = try await projector.updateBaseScreen(TestFrames.music(requestId: 1, header: "Music", title: "A", artist: "B", playing: true))
        projector.modeChanged(.huMode)
        projector.modeChanged(.sabMode)
        _ = try await projector.updateBaseScreen(TestFrames.music(requestId: 2, header: "Music", title: "A", artist: "B", playing: true))

        XCTAssertEqual([1, 2], dash.requestIds(of: .mysteryBox))
    }

    /// A frame written before the cluster confirmed the handover may have been discarded, and the
    /// mode says nothing new when that confirmation arrives on top of an assumed grant.
    func testShouldWriteTheSameBaseFrameAgainAfterTheShownBaseWasInvalidated() async throws {
        let dash = ackingDash()
        let projector = startedProjector(dash)

        _ = try await projector.updateBaseScreen(TestFrames.music(requestId: 1, header: "Music", title: "A", artist: "B", playing: true))
        projector.invalidateShownBase()
        _ = try await projector.updateBaseScreen(TestFrames.music(requestId: 2, header: "Music", title: "A", artist: "B", playing: true))

        XCTAssertEqual([1, 2], dash.requestIds(of: .mysteryBox))
    }

    func testShouldWriteTheSameBaseFrameAgainAfterAPopUp() async throws {
        let dash = ackingDash()
        let projector = startedProjector(dash)

        _ = try await projector.updateBaseScreen(TestFrames.music(requestId: 1, header: "Music", title: "A", artist: "B", playing: true))
        _ = try await projector.postPopUp(QueuedPopUp(id: "p", message: "Hi", icon: .incomingCall))
        try await projector.dismissActivePopUp()
        _ = try await projector.updateBaseScreen(TestFrames.music(requestId: 2, header: "Music", title: "A", artist: "B", playing: true))

        let baseIds = dash.requestIds(of: .mysteryBox)
        XCTAssertEqual(2, baseIds.filter { $0 == 1 || $0 == 2 }.count)
        XCTAssertTrue(baseIds.contains(2))
    }

    /// A popup posted while a base frame waits for its Receipt covers that frame on the cluster.
    /// The base that returns afterwards must not record itself as shown, or the same base written
    /// once the popup is gone is skipped and the cluster stays on whatever the popup left behind.
    func testShouldWriteTheSameBaseFrameAgainWhenAPopUpCameInWhileItWasInFlight() async throws {
        let dash = FakeDash()
        dash.reply(.silent)
        let projector = startedProjector(dash)

        let base = Task { try await projector.updateBaseScreen(TestFrames.music(requestId: 1, header: "Music", title: "A", artist: "B", playing: true)) }
        await eventually { dash.writes.count == 1 }
        let popUp = Task { try await projector.postPopUp(QueuedPopUp(id: "p", message: "Hi", icon: .incomingCall)) }
        await settle()
        dash.ackLast()
        await eventually { dash.writes.count == 2 }
        dash.ackLast()
        _ = try await base.value
        _ = try await popUp.value

        let again = Task { try await projector.updateBaseScreen(TestFrames.music(requestId: 2, header: "Music", title: "A", artist: "B", playing: true)) }
        await eventually { dash.writes.count == 3 }

        XCTAssertEqual(2, dash.writes.last?[1], "The repeat of the covered base has to reach the wire")
        dash.ackLast()
        _ = try await again.value
    }

    func testShouldWriteTheSameBaseFrameAgainAfterTheBtuRejectedIt() async throws {
        let dash = FakeDash()
        dash.reply { payload in .receipt(status: payload[1] == 1 ? 0x0C : 0x00) }
        let projector = startedProjector(dash)

        var rejected = false
        do {
            _ = try await projector.updateBaseScreen(TestFrames.music(requestId: 1, header: "Music", title: "A", artist: "B", playing: true))
        } catch {
            rejected = true
        }
        _ = try await projector.updateBaseScreen(TestFrames.music(requestId: 2, header: "Music", title: "A", artist: "B", playing: true))

        XCTAssertTrue(rejected)
        XCTAssertEqual([1, 2], dash.requestIds(of: .mysteryBox))
    }

    func testStopForgetsEverything() async throws {
        let dash = ackingDash()
        let projector = startedProjector(dash)
        _ = try await projector.updateBaseScreen(TestFrames.idle(requestId: 1))

        projector.stop()
        XCTAssertTrue(projector.renderState.isIdle)

        _ = try await projector.updateBaseScreen(TestFrames.idle(requestId: 2))
        XCTAssertEqual([1, 2], dash.requestIds(of: .mysteryBox), "Nothing is believed shown after stop")
    }
}

final class PopUpPriorityTests: XCTestCase {

    func testRanksMatchTheReferenceClientWhereLowerMeansMoreUrgent() {
        XCTAssertEqual(1, PopUpPriority.incomingCall.rank)
        XCTAssertEqual(100, PopUpPriority.navigationAlert.rank)
    }

    func testCallOutranksNavigationWhichOutranksNotifications() {
        XCTAssertTrue(PopUpPriority.incomingCall.outranks(.navigationAlert))
        XCTAssertTrue(PopUpPriority.navigationAlert.outranks(.systemNotification))
        XCTAssertFalse(PopUpPriority.systemNotification.outranks(.incomingCall))
    }

    func testAPriorityDoesNotOutrankItself() {
        XCTAssertFalse(PopUpPriority.incomingCall.outranks(.incomingCall))
    }
}

/// `TestFrames` stands in for real screens in the projector tests; this proves its bytes.
final class TestFramesTests: XCTestCase {

    /// Captured from the music preset with `(1, "Music", "Café", "Artist", playing: true)`.
    private let musicGoldenBytes =
        "01 01 0E 05 4D 75 73 69 63 00 02 0E 01 0E 04 00 0D 02 0E 05 00 0D 0F 00 05 43 61 66 "
        + "C3 A9 00 06 41 72 74 69 73 74 00"

    /// Captured the same way from the idle preset.
    private let idleGoldenBytes = "01 01 01 00 02 01 00 00 01 00 00 00"

    func testTheHandBuiltMusicFrameEncodesToThePresetBytes() throws {
        XCTAssertEqual(
            musicGoldenBytes,
            hex(try FrameEncoder.encodeLiveScreen(TestFrames.music(requestId: 1, header: "Music", title: "Café", artist: "Artist", playing: true)))
        )
    }

    func testTheHandBuiltIdleFrameEncodesToThePresetBytes() throws {
        XCTAssertEqual(idleGoldenBytes, hex(try FrameEncoder.encodeLiveScreen(TestFrames.idle(requestId: 1))))
    }
}
