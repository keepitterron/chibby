// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// No Receipt arrived for a frame within the receipt timeout.
public struct ProjectionTimeoutError: Error, Equatable, Sendable, CustomStringConvertible {
    public let commandId: CommandId
    public let requestId: Int

    public init(commandId: CommandId, requestId: Int) {
        self.commandId = commandId
        self.requestId = requestId
    }

    public var description: String {
        "Watchdog expired waiting for Receipt on command 0x" + String(format: "%02X", commandId.value)
            + " (requestId=\(requestId))"
    }
}

/// The cluster answered a frame with a Receipt whose status is not a success.
public struct ProjectionRejectedError: Error, Equatable, Sendable, CustomStringConvertible {
    /// The Receipt's status byte.
    public let status: Int

    /// Offset of the byte the cluster rejected, when the Receipt carries one.
    public let errorPosition: Int?

    public init(status: Int, errorPosition: Int? = nil) {
        self.status = status
        self.errorPosition = errorPosition
    }

    public var description: String {
        "Projection frame rejected by BTU: status=\(status), errorPosition=\(errorPosition.map(String.init) ?? "nil")"
    }
}

/// Single owner of the Data Communication ControlPoint write path.
///
/// One writer (a FIFO queue), because the BTU takes one command in flight at a time; every
/// ControlPoint notification of the session goes through ``receive(controlPointNotification:)``;
/// and each write waits for the Receipt matching its command id and request id, with a 2000 ms
/// watchdog. A Receipt whose status is not a success fails the write with
/// ``ProjectionRejectedError``; no Receipt in time fails it with ``ProjectionTimeoutError``.
///
/// The watchdog is measured with the injected ``SessionClock``: it fires from a timer, and
/// ``tick()`` expires it too, so a wait that fell due while the process was suspended ends on the
/// next event that wakes it.
public final class ControlPointGateway: @unchecked Sendable {

    /// Writes one frame to the DataCommunication ControlPoint characteristic (without response).
    public typealias Write = @Sendable (Data) async throws -> Void

    /// How long a written frame waits for its Receipt.
    public static let defaultReceiptTimeout: Duration = .seconds(2)

    private final class Waiter {
        let commandId: CommandId
        let requestId: Int
        var receipt: Receipt?
        var failure: Error?
        var continuation: CheckedContinuation<Receipt, Error>?
        var deadline: ContinuousClock.Instant?
        var timer: ClockTimer?

        init(commandId: CommandId, requestId: Int) {
            self.commandId = commandId
            self.requestId = requestId
        }
    }

    private struct QueuedTurn {
        let ticket: Int
        let continuation: CheckedContinuation<Void, Error>
    }

    private let write: Write
    private let clock: any SessionClock
    private let receiptTimeout: Duration

    private let lock = NSLock()
    private var busy = false
    private var queue: [QueuedTurn] = []
    private var nextTicket = 0
    private var waiter: Waiter?

    public init(
        write: @escaping Write,
        clock: any SessionClock = SystemClock(),
        receiptTimeout: Duration = ControlPointGateway.defaultReceiptTimeout
    ) {
        self.write = write
        self.clock = clock
        self.receiptTimeout = receiptTimeout
    }

    /// Queues `payload` and writes it as soon as the wire is free, then waits for its Receipt.
    ///
    /// No second frame is written until the one in flight has been acknowledged or its watchdog
    /// has expired. A dispatch cancelled while it waits for its turn leaves the queue without
    /// reaching the wire.
    public func dispatch(commandId: CommandId, requestId: Int, payload: Data) async throws -> Receipt {
        try await acquireTurn()
        defer { releaseTurn() }
        return try await sendFrameAndWaitForReceipt(commandId: commandId, requestId: requestId, payload: payload)
    }

    /// Hands a ControlPoint notification to the write waiting for it. Anything that is not the
    /// Receipt of the frame in flight (another command, another request id, an unparseable payload)
    /// is ignored.
    public func receive(controlPointNotification payload: Data) {
        guard let receipt = try? ReceiptParser.parse(payload) else { return }
        lock.lock()
        guard let target = waiter,
              target.commandId == receipt.commandId,
              target.requestId == receipt.requestId,
              target.receipt == nil,
              target.failure == nil
        else {
            lock.unlock()
            return
        }
        guard let continuation = target.continuation else {
            // Arrived while the write itself was still returning.
            target.receipt = receipt
            lock.unlock()
            return
        }
        target.continuation = nil
        target.receipt = receipt
        waiter = nil
        let timer = target.timer
        lock.unlock()
        timer?.cancel()
        continuation.resume(returning: receipt)
    }

    /// Expires the Receipt wait when its deadline has passed.
    public func tick() {
        let now = clock.now
        let expired: Waiter? = lock.synchronized {
            guard let target = waiter, let deadline = target.deadline, now >= deadline else { return nil }
            return target
        }
        if let expired { expire(expired) }
    }

    /// Fails the write in flight and every queued one with `CancellationError`. The gateway can be
    /// used again afterwards; no Receipt of the earlier writes answers a later one.
    public func stop() {
        lock.lock()
        let queued = queue
        queue = []
        let target = waiter
        lock.unlock()
        for turn in queued {
            turn.continuation.resume(throwing: CancellationError())
        }
        if let target { fail(target, with: CancellationError()) }
    }

    /// Whether a written frame is waiting for its Receipt.
    public var isAwaitingReceipt: Bool {
        lock.synchronized { waiter?.continuation != nil }
    }

    // MARK: Turn taking

    private func acquireTurn() async throws {
        let ticket = lock.synchronized { () -> Int in
            nextTicket += 1
            return nextTicket
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.lock()
                if Task.isCancelled {
                    lock.unlock()
                    continuation.resume(throwing: CancellationError())
                } else if !busy {
                    busy = true
                    lock.unlock()
                    continuation.resume()
                } else {
                    queue.append(QueuedTurn(ticket: ticket, continuation: continuation))
                    lock.unlock()
                }
            }
        } onCancel: {
            lock.lock()
            guard let index = queue.firstIndex(where: { $0.ticket == ticket }) else {
                lock.unlock()
                return
            }
            let turn = queue.remove(at: index)
            lock.unlock()
            turn.continuation.resume(throwing: CancellationError())
        }
    }

    /// Passes the wire to the next queued dispatch, which keeps it busy, or frees it.
    private func releaseTurn() {
        lock.lock()
        if queue.isEmpty {
            busy = false
            lock.unlock()
        } else {
            let next = queue.removeFirst()
            lock.unlock()
            next.continuation.resume()
        }
    }

    // MARK: Write and Receipt

    private func sendFrameAndWaitForReceipt(commandId: CommandId, requestId: Int, payload: Data) async throws -> Receipt {
        let target = Waiter(commandId: commandId, requestId: requestId)
        // Armed before the write: the Receipt can arrive before the write call returns.
        lock.synchronized { waiter = target }
        do {
            try await write(payload)
        } catch {
            lock.synchronized { if waiter === target { waiter = nil } }
            throw error
        }

        let receipt = try await awaitReceipt(target)

        if !receipt.isSuccess {
            throw ProjectionRejectedError(status: Int(receipt.status.code), errorPosition: receipt.errorPosition)
        }
        return receipt
    }

    private func awaitReceipt(_ target: Waiter) async throws -> Receipt {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Receipt, Error>) in
                lock.lock()
                if let receipt = target.receipt {
                    if waiter === target { waiter = nil }
                    lock.unlock()
                    continuation.resume(returning: receipt)
                    return
                }
                if let failure = target.failure {
                    lock.unlock()
                    continuation.resume(throwing: failure)
                    return
                }
                if Task.isCancelled {
                    if waiter === target { waiter = nil }
                    lock.unlock()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                target.continuation = continuation
                let deadline = clock.now.advanced(by: receiptTimeout)
                target.deadline = deadline
                target.timer = clock.schedule(at: deadline) { [weak self] in self?.expire(target) }
                lock.unlock()
            }
        } onCancel: {
            fail(target, with: CancellationError())
        }
    }

    private func expire(_ target: Waiter) {
        fail(target, with: ProjectionTimeoutError(commandId: target.commandId, requestId: target.requestId))
    }

    /// Ends the wait of `target` with `error`, unless it already ended.
    private func fail(_ target: Waiter, with error: Error) {
        lock.lock()
        guard target.receipt == nil, target.failure == nil else {
            lock.unlock()
            return
        }
        if waiter === target { waiter = nil }
        guard let continuation = target.continuation else {
            target.failure = error
            lock.unlock()
            return
        }
        target.continuation = nil
        target.failure = error
        let timer = target.timer
        lock.unlock()
        timer?.cancel()
        continuation.resume(throwing: error)
    }
}
