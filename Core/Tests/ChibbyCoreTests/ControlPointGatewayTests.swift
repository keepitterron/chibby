// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class ControlPointGatewayTests: XCTestCase {

    func testReusedIdNeedsFreshReceipt() async throws {
        let clock = ManualClock()
        let dash = FakeDash()
        let gateway = makeGateway(dash, clock: clock)
        let ids = RequestIdGenerator()
        let first = ids.nextId()
        _ = try await gateway.dispatch(commandId: .requestSabMode, requestId: first, payload: Data([10, UInt8(first)]))
        for _ in 0..<254 { _ = ids.nextId() }
        let wrapped = ids.nextId()
        XCTAssertEqual(first, wrapped)
        dash.reply(.silent)

        let second = Task { try await gateway.dispatch(commandId: .requestSabMode, requestId: wrapped, payload: Data([10, UInt8(wrapped)])) }
        await eventually { gateway.isAwaitingReceipt }
        await clock.advance(by: .seconds(2))

        let result = await second.result
        XCTAssertTrue((try? result.get()) == nil)
        XCTAssertTrue(error(of: result) is ProjectionTimeoutError)
    }

    func testShouldSucceedWhenReceiptArrivesWithStatusSuccess() async throws {
        let dash = FakeDash()
        dash.reply(.receipt(status: 0x01))
        let gateway = makeGateway(dash, clock: ManualClock())

        let receipt = try await gateway.dispatch(commandId: .requestSabMode, requestId: 0x05, payload: Data([0x0A, 0x05]))

        XCTAssertEqual(CommandId.requestSabMode, receipt.commandId)
        XCTAssertEqual(0x05, receipt.requestId)
        XCTAssertEqual(ReceiptStatus.success, receipt.status)
        XCTAssertTrue(receipt.isSuccess)
    }

    /// A Receipt delivered after the write returned, as a real dash does, is matched the same way.
    func testShouldSucceedWhenTheReceiptArrivesAfterTheWriteReturned() async throws {
        let dash = FakeDash()
        dash.reply(.silent)
        let gateway = makeGateway(dash, clock: ManualClock())

        let task = Task { try await gateway.dispatch(commandId: .mysteryBox, requestId: 7, payload: Data([0x01, 7])) }
        await eventually { gateway.isAwaitingReceipt }
        dash.notify([0x01, 7, 0x00])

        let receipt = try await task.value
        XCTAssertEqual(7, receipt.requestId)
        XCTAssertEqual(ReceiptStatus.successAlt, receipt.status)
    }

    func testShouldFailWhenReceiptNeverArrivesWithWatchdogTimeout() async {
        let clock = ManualClock()
        let dash = FakeDash()
        dash.reply(.silent)
        let gateway = makeGateway(dash, clock: clock)

        let task = Task { try await gateway.dispatch(commandId: .requestSabMode, requestId: 0x05, payload: Data([0x0A, 0x05])) }
        await eventually { gateway.isAwaitingReceipt }

        await clock.advance(by: .milliseconds(1999))
        XCTAssertTrue(gateway.isAwaitingReceipt, "The watchdog is 2000 ms")

        await clock.advance(by: .milliseconds(1))
        let result = await task.result
        XCTAssertEqual(
            ProjectionTimeoutError(commandId: .requestSabMode, requestId: 0x05),
            error(of: result) as? ProjectionTimeoutError
        )
    }

    /// A suspended process runs no timer: the next tick after the deadline expires the wait.
    func testTickExpiresAWaitWhoseDeadlinePassedWhileSuspended() async {
        let clock = ManualClock()
        let dash = FakeDash()
        dash.reply(.silent)
        let gateway = makeGateway(dash, clock: clock)

        let task = Task { try await gateway.dispatch(commandId: .mysteryBox, requestId: 3, payload: Data([0x01, 3])) }
        await eventually { gateway.isAwaitingReceipt }

        clock.skip(by: .seconds(1))
        gateway.tick()
        XCTAssertTrue(gateway.isAwaitingReceipt, "Not due yet")

        clock.skip(by: .seconds(10))
        gateway.tick()

        let result = await task.result
        XCTAssertTrue(error(of: result) is ProjectionTimeoutError)
        XCTAssertEqual(0, clock.pendingTimerCount, "The expired wait's timer is cancelled")
    }

    /// The gateway outlives the session; the receipts it saw do not answer the next one's frames.
    func testShouldNotAnswerTheNextSessionWithAReceiptFromThePreviousOne() async throws {
        let clock = ManualClock()
        let dash = FakeDash()
        let gateway = makeGateway(dash, clock: clock)
        _ = try await gateway.dispatch(commandId: .requestSabMode, requestId: 0x05, payload: Data([0x0A, 0x05]))
        gateway.stop()

        dash.reply(.silent)
        let task = Task { try await gateway.dispatch(commandId: .requestSabMode, requestId: 0x05, payload: Data([0x0A, 0x05])) }
        await eventually { gateway.isAwaitingReceipt }
        await clock.advance(by: .seconds(2))

        let result = await task.result
        XCTAssertTrue(error(of: result) is ProjectionTimeoutError, "got \(result)")
    }

    func testShouldFailAndExposeErrorPositionWhenReceiptStatusIsNotZero() async {
        let dash = FakeDash()
        dash.reply(.receipt(status: 0x0C, errorPosition: 0x04))
        let gateway = makeGateway(dash, clock: ManualClock())

        do {
            _ = try await gateway.dispatch(commandId: .requestSabMode, requestId: 0x05, payload: Data([0x0A, 0x05]))
            XCTFail("Expected failure on rejected receipt")
        } catch let rejected as ProjectionRejectedError {
            XCTAssertEqual(0x0C, rejected.status)
            XCTAssertEqual(4, rejected.errorPosition)
        } catch {
            XCTFail("Expected ProjectionRejectedError but got \(error)")
        }
    }

    func testShouldIgnoreAReceiptForAnotherCommandOrRequest() async throws {
        let dash = FakeDash()
        dash.reply(.silent)
        let gateway = makeGateway(dash, clock: ManualClock())

        let task = Task { try await gateway.dispatch(commandId: .mysteryBox, requestId: 10, payload: Data([0x01, 10])) }
        await eventually { gateway.isAwaitingReceipt }
        dash.notify([0x0A, 10, 0x00])
        dash.notify([0x01, 11, 0x00])
        dash.notify([0xEE, 10, 0x00])
        dash.notify([0x01])
        await settle()
        XCTAssertTrue(gateway.isAwaitingReceipt)

        dash.notify([0x01, 10, 0x01])
        let receipt = try await task.value
        XCTAssertEqual(10, receipt.requestId)
    }

    func testShouldSerializeTwoConcurrentDispatches() async throws {
        let dash = FakeDash()
        dash.reply(.silent)
        let gateway = makeGateway(dash, clock: ManualClock())

        let first = Task { try await gateway.dispatch(commandId: .mysteryBox, requestId: 10, payload: Data([0x01, 10, 0x00])) }
        await eventually { dash.writes.count == 1 }
        let second = Task { try await gateway.dispatch(commandId: .requestSabMode, requestId: 20, payload: Data([0x0A, 20])) }
        await settle()

        XCTAssertEqual(
            [10],
            dash.writes.map { Int($0[1]) },
            "Only the first command may be on the wire until its Receipt arrives"
        )

        dash.notify([0x01, 10, 0x00])
        await eventually { dash.writes.count == 2 }

        XCTAssertEqual(
            [10, 20],
            dash.writes.map { Int($0[1]) },
            "The queued SAB_MODE request must be written once the first command is acknowledged"
        )

        dash.notify([0x0A, 20, 0x00])
        _ = try await first.value
        _ = try await second.value
    }

    func testShouldWriteTheTwoBytePayloadAsGiven() async throws {
        let dash = FakeDash()
        let gateway = makeGateway(dash, clock: ManualClock())

        _ = try await gateway.dispatch(commandId: .requestSabMode, requestId: 0x05, payload: Data([0x0A, 0x05]))

        XCTAssertEqual([Data([0x0A, 0x05])], dash.writes)
    }

    /// A dispatch cancelled while it waits for its turn leaves the queue without reaching the wire,
    /// and the next one is written as soon as the wire is free.
    func testADispatchCancelledWhileQueuedLeavesTheQueue() async throws {
        let clock = ManualClock()
        let dash = FakeDash()
        // Request 1 never gets its Receipt, so it holds the wire until its watchdog.
        dash.reply { payload in payload[1] == 1 ? .silent : .receipt(status: 0x00) }
        let gateway = makeGateway(dash, clock: clock)

        let holder = Task { try await gateway.dispatch(commandId: .mysteryBox, requestId: 1, payload: Data([0x01, 1])) }
        await eventually { gateway.isAwaitingReceipt }
        let queued = Task { try await gateway.dispatch(commandId: .mysteryBox, requestId: 2, payload: Data([0x01, 2])) }
        await settle()
        queued.cancel()
        let queuedResult = await queued.result
        XCTAssertTrue(error(of: queuedResult) is CancellationError)

        await clock.advance(by: .seconds(3))
        let holderError = await failure(of: holder)
        XCTAssertTrue(holderError is ProjectionTimeoutError)

        _ = try await gateway.dispatch(commandId: .mysteryBox, requestId: 3, payload: Data([0x01, 3]))

        XCTAssertEqual([1, 3], dash.writes.map { Int($0[1]) }, "The cancelled frame never reached the wire")
    }

    func testStopFailsTheWriteInFlightAndEveryQueuedOne() async throws {
        let dash = FakeDash()
        dash.reply(.silent)
        let gateway = makeGateway(dash, clock: ManualClock())

        let inFlight = Task { try await gateway.dispatch(commandId: .mysteryBox, requestId: 1, payload: Data([0x01, 1])) }
        await eventually { gateway.isAwaitingReceipt }
        let queued = Task { try await gateway.dispatch(commandId: .mysteryBox, requestId: 2, payload: Data([0x01, 2])) }
        await settle()

        gateway.stop()

        let inFlightError = await failure(of: inFlight)
        let queuedError = await failure(of: queued)
        XCTAssertTrue(inFlightError is CancellationError)
        XCTAssertTrue(queuedError is CancellationError)
        XCTAssertEqual([1], dash.writes.map { Int($0[1]) })

        dash.reply(.receipt(status: 0x01))
        let receipt = try await gateway.dispatch(commandId: .mysteryBox, requestId: 3, payload: Data([0x01, 3]))
        XCTAssertEqual(3, receipt.requestId, "The gateway can be used again after stop")
    }

    func testAWriteThatThrowsFailsTheDispatchAndFreesTheWire() async throws {
        struct Unreachable: Error {}
        let attempts = Locked(0)
        let gateway = ControlPointGateway(
            write: { _ in
                attempts.mutate { $0 += 1 }
                throw Unreachable()
            },
            clock: ManualClock()
        )

        do {
            _ = try await gateway.dispatch(commandId: .mysteryBox, requestId: 1, payload: Data([0x01, 1]))
            XCTFail("Expected the write error")
        } catch {
            XCTAssertTrue(error is Unreachable)
        }
        XCTAssertFalse(gateway.isAwaitingReceipt)
        do {
            _ = try await gateway.dispatch(commandId: .mysteryBox, requestId: 2, payload: Data([0x01, 2]))
        } catch {}
        XCTAssertEqual(2, attempts.value)
    }
}

func error<T>(of result: Result<T, Error>) -> Error? {
    if case .failure(let error) = result { return error }
    return nil
}

/// The error `task` ended with, or `nil` when it succeeded.
func failure<T>(of task: Task<T, Error>) async -> Error? {
    error(of: await task.result)
}
