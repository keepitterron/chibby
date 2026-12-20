// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

/// The ACTIVE_INDICATORS_CONTROL frame carries the whole bitmask, so every indicator has to be
/// OR-ed into a single owner before it reaches the wire.
final class ActiveIndicatorsPublisherTests: XCTestCase {

    /// A publisher writing through a real projector to a dash that acknowledges everything.
    private func publisherOnDash() -> (ActiveIndicatorsPublisher, FakeDash) {
        let dash = FakeDash()
        dash.reply(.receipt(status: 0x00))
        let projector = DefaultScreenProjector(requestIdGenerator: RequestIdGenerator(), gateway: makeGateway(dash, clock: ManualClock()))
        return (ActiveIndicatorsPublisher(screenProjector: projector), dash)
    }

    /// The bitmask of every ACTIVE_INDICATORS_CONTROL frame that reached the dash.
    private func indicatorMasks(_ dash: FakeDash) -> [Int] {
        dash.writes(of: .activeIndicatorsControl).map { Int($0[3]) }
    }

    func testRefreshRepairsFailedMask() async {
        let projector = GatedIndicatorProjector()
        let publisher = ActiveIndicatorsPublisher(screenProjector: projector)
        projector.failNextWrite = true
        await publisher.set(.music, enabled: true)
        await publisher.refresh()
        XCTAssertEqual([4], projector.masks)
        await publisher.set(.music, enabled: true)
        XCTAssertEqual([4], projector.masks)
    }

    func testCombinesEveryIndicatorIntoASingleMask() async {
        let (publisher, dash) = publisherOnDash()

        await publisher.set(.music, enabled: true)
        await publisher.set(.navigation, enabled: true)

        XCTAssertEqual([0x04, 0x06], indicatorMasks(dash))
    }

    func testClearsTheBitWhenAnIndicatorGoesOff() async {
        let (publisher, dash) = publisherOnDash()

        await publisher.set(.phone, enabled: true)
        await publisher.set(.music, enabled: true)
        await publisher.set(.phone, enabled: false)

        XCTAssertEqual([0x01, 0x05, 0x04], indicatorMasks(dash))
    }

    func testDoesNotEmitWhenTheMaskDoesNotChange() async {
        let (publisher, dash) = publisherOnDash()

        // Sources re-publish on every state change of their own, so an unchanged mask must not
        // spend a write on the shared ControlPoint.
        await publisher.set(.mute, enabled: false)
        await publisher.set(.music, enabled: true)
        await publisher.set(.music, enabled: true)

        XCTAssertEqual([0x04], indicatorMasks(dash))
    }

    func testStateFollowsTheEnabledSetAfterEachToggle() async {
        let (publisher, _) = publisherOnDash()

        XCTAssertEqual([], publisher.state)

        await publisher.set(.music, enabled: true)
        XCTAssertEqual([.music], publisher.state)

        await publisher.set(.navigation, enabled: true)
        XCTAssertEqual([.music, .navigation], publisher.state)

        await publisher.set(.music, enabled: false)
        XCTAssertEqual([.navigation], publisher.state)
    }

    func testStateAgreesWithTheMaskThatReachesTheCluster() async {
        let (publisher, _) = publisherOnDash()

        await publisher.set(.phone, enabled: true)
        await publisher.set(.message, enabled: true)

        XCTAssertEqual(ActiveIndicator.maskOf(publisher.state), publisher.mask)
        XCTAssertEqual(0x09, publisher.mask)
    }

    func testAnUnchangedMaskNeitherChangesStateNorWrites() async {
        let (publisher, dash) = publisherOnDash()
        await publisher.set(.music, enabled: true)

        await publisher.set(.music, enabled: true)

        XCTAssertEqual([.music], publisher.state, "Only the state already in force")
        XCTAssertEqual([0x04], indicatorMasks(dash))
    }

    func testClearDropsEveryIndicatorWithoutWritingToTheCluster() async {
        let (publisher, dash) = publisherOnDash()
        await publisher.set(.music, enabled: true)

        publisher.clear()

        XCTAssertEqual([], publisher.state)
        XCTAssertEqual(0, publisher.mask)
        XCTAssertEqual([0x04], indicatorMasks(dash), "Session over: nothing more reaches the wire")
    }

    func testForgetStartsTheNextSessionFromAnEmptyMask() async {
        let (publisher, dash) = publisherOnDash()

        await publisher.set(.phone, enabled: true)
        publisher.forget()
        await publisher.set(.phone, enabled: true)

        XCTAssertEqual(
            [0x01, 0x01],
            indicatorMasks(dash),
            "The second session's first PHONE also projects: forget zeroed the mask in between"
        )
    }

    func testSettingTheWholeSetWritesOnce() async {
        let (publisher, dash) = publisherOnDash()

        await publisher.set([.music, .navigation, .message])
        await publisher.set([.navigation, .message, .music])
        await publisher.set([.music])

        XCTAssertEqual([0x0E, 0x04], indicatorMasks(dash))
        XCTAssertEqual([.music], publisher.state)
    }

    /// Owning the value is not owning the order.
    ///
    /// Computing the mask under a lock and writing outside it would let two sources toggling at once
    /// — music starting while a call comes in, which is the ordinary case — compute 0x04 then 0x05
    /// and enqueue the writes the other way round. Since an unchanged mask is never re-sent, on
    /// purpose, nothing would repair it afterwards.
    func testProjectsMasksInTheOrderTheyWereComputed() async {
        let projector = GatedIndicatorProjector()
        let publisher = ActiveIndicatorsPublisher(screenProjector: projector)
        projector.gateNextWrite()

        let first = Task { await publisher.set(.music, enabled: true) }
        await eventually { projector.isHoldingWrite } // parked inside the write, holding the mask it computed
        let second = Task { await publisher.set(.phone, enabled: true) }
        await settle()

        projector.releaseGatedWrite()
        await first.value
        await second.value

        XCTAssertEqual(
            [0x04, 0x05],
            projector.masks,
            "Music alone first, then music and phone: the order the masks were computed in"
        )
    }

    /// A mask whose write failed never reached the cluster. Taking it for projected would leave the
    /// bar stale until some other bit moved, because an unchanged mask is not re-sent.
    func testAMaskWhoseWriteFailedGoesOutAgainOnTheNextPublish() async {
        let projector = GatedIndicatorProjector()
        let publisher = ActiveIndicatorsPublisher(screenProjector: projector)

        projector.failNextWrite = true
        await publisher.set(.music, enabled: true)
        await publisher.set(.music, enabled: true)
        await publisher.set(.music, enabled: true)

        XCTAssertEqual([0x04], projector.masks, "One write that lands, after the one that failed")
        XCTAssertEqual([.music], publisher.state)
    }

    /// The phone would otherwise keep an icon lit on the cluster that the app believes it turned
    /// off, for the rest of the ride.
    func testAnIndicatorTurnedOffWhileAnotherWriteIsInFlightReallyGoesOut() async {
        let projector = GatedIndicatorProjector()
        let publisher = ActiveIndicatorsPublisher(screenProjector: projector)
        await publisher.set(.phone, enabled: true)
        projector.gateNextWrite()

        let lighting = Task { await publisher.set(.music, enabled: true) }
        await eventually { projector.isHoldingWrite }
        let clearing = Task { await publisher.set(.phone, enabled: false) }
        await settle()

        projector.releaseGatedWrite()
        await lighting.value
        await clearing.value

        XCTAssertEqual(publisher.mask, projector.masks.last, "The last mask on the wire has to be the one the publisher believes it left")
        XCTAssertEqual(0x04, projector.masks.last, "Phone off, music on")
    }
}

/// Parks the first indicator write it is given until released, so a second caller can be let
/// through in between.
final class GatedIndicatorProjector: ScreenProjector, @unchecked Sendable {

    private let lock = NSLock()
    private var recorded: [Int] = []
    private var failNext = false
    private var armed = false
    private var held: CheckedContinuation<Void, Never>?

    var masks: [Int] { lock.synchronized { recorded } }

    /// Set by a test: the next write fails instead of reaching the cluster.
    var failNextWrite: Bool {
        get { lock.synchronized { failNext } }
        set { lock.synchronized { failNext = newValue } }
    }

    var isHoldingWrite: Bool { lock.synchronized { held != nil } }

    func gateNextWrite() {
        lock.synchronized { armed = true }
    }

    func releaseGatedWrite() {
        let gate: CheckedContinuation<Void, Never>? = lock.synchronized {
            defer { held = nil }
            return held
        }
        gate?.resume()
    }

    var renderState: RenderState { .idle }

    func updateBaseScreen(_ frame: any EncodableProjectionFrame) async throws -> Receipt {
        throw ProjectionError("not part of this test")
    }

    func invalidateShownBase() {}

    func postPopUp(_ popUp: QueuedPopUp) async throws -> Receipt {
        throw ProjectionError("not part of this test")
    }

    func dismissActivePopUp() async throws {}

    func updateActiveIndicators(mask: Int) async throws -> Receipt {
        let (fail, gate): (Bool, Bool) = lock.synchronized {
            if failNext {
                failNext = false
                return (true, false)
            }
            defer { armed = false }
            return (false, armed)
        }
        if fail {
            throw ProjectionTimeoutError(commandId: .activeIndicatorsControl, requestId: 0)
        }
        if gate {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                lock.synchronized { held = continuation }
            }
        }
        lock.synchronized { recorded.append(mask) }
        return Receipt(commandId: .activeIndicatorsControl, requestId: 0, status: .success)
    }
}
