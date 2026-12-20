// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

/// Waits, in real time but at most `timeout` seconds, until `condition` holds. For outcomes the
/// session reaches asynchronously; it returns as soon as the condition is true.
func eventually(
    _ message: @autoclosure () -> String = "condition never became true",
    timeout: TimeInterval = 2,
    file: StaticString = #filePath,
    line: UInt = #line,
    _ condition: () -> Bool
) async {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        if Date() > deadline {
            XCTFail(message(), file: file, line: line)
            return
        }
        await Task.yield()
        try? await Task.sleep(nanoseconds: 100_000)
    }
}

/// Lets started work run before asserting that something did *not* happen.
func settle() async {
    await ManualClock.settle()
}

/// A thread-safe box.
final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) {
        stored = value
    }

    var value: Value {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); defer { lock.unlock() }; stored = newValue }
    }

    func mutate<T>(_ body: (inout Value) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&stored)
    }
}

/// Collects every element of a stream in the background.
final class StreamLog<Element: Sendable>: @unchecked Sendable {
    private let items = Locked<[Element]>([])
    private let ended = Locked(false)
    private var task: Task<Void, Never>?

    init(_ stream: AsyncStream<Element>) {
        task = Task { [items, ended] in
            for await item in stream {
                items.mutate { $0.append(item) }
            }
            ended.value = true
        }
    }

    var all: [Element] { items.value }
    var hasEnded: Bool { ended.value }

    deinit { task?.cancel() }
}

/// The dash as seen from the DataCommunication ControlPoint: records every frame written to it and
/// answers each with a Receipt, delivered synchronously from inside the write — the order a fast
/// dash produces — unless told otherwise.
final class FakeDash: @unchecked Sendable {

    enum Reply {
        /// A Receipt `[command, requestId, status]`, plus the error position when given.
        case receipt(status: UInt8, errorPosition: UInt8? = nil)
        /// No Receipt at all.
        case silent
    }

    private let state = Locked<[Data]>([])
    private let replyRule = Locked<@Sendable (Data) -> Reply>({ _ in .receipt(status: 0x01) })
    private let sink = Locked<(@Sendable (Data) -> Void)?>(nil)

    /// Where Receipts go: the gateway's or the session's `receive(controlPointNotification:)`.
    func deliver(to receiver: @escaping @Sendable (Data) -> Void) {
        sink.value = receiver
    }

    /// How the dash answers every frame from now on.
    func reply(_ rule: @escaping @Sendable (Data) -> Reply) {
        replyRule.value = rule
    }

    func reply(_ reply: Reply) {
        replyRule.value = { _ in reply }
    }

    var writes: [Data] { state.value }

    /// Request ids of the frames written with `command`.
    func requestIds(of command: CommandId) -> [Int] {
        writes.filter { $0.first == command.value }.map { Int($0[$0.startIndex + 1]) }
    }

    func writes(of command: CommandId) -> [Data] {
        writes.filter { $0.first == command.value }
    }

    /// Sends a ControlPoint notification of the test's choosing.
    func notify(_ bytes: [UInt8]) {
        sink.value?(Data(bytes))
    }

    /// Answers the last frame written with a success Receipt.
    func ackLast() {
        guard let last = writes.last else { return }
        notify([last[last.startIndex], last[last.startIndex + 1], 0x00])
    }

    /// The write closure to hand to the gateway or the session.
    var write: ControlPointGateway.Write {
        { [self] payload in self.handle(payload) }
    }

    private func handle(_ payload: Data) {
        state.mutate { $0.append(Data(payload)) }
        let bytes = [UInt8](payload)
        switch replyRule.value(payload) {
        case .silent:
            break
        case .receipt(let status, let errorPosition):
            var receipt = [bytes[0], bytes.count > 1 ? bytes[1] : 0x01, status]
            if let errorPosition { receipt.append(errorPosition) }
            notify(receipt)
        }
    }
}

/// A gateway wired to `dash`.
func makeGateway(_ dash: FakeDash, clock: ManualClock) -> ControlPointGateway {
    let gateway = ControlPointGateway(write: dash.write, clock: clock)
    dash.deliver { [weak gateway] in gateway?.receive(controlPointNotification: $0) }
    return gateway
}

func hex(_ data: Data) -> String {
    data.map { String(format: "%02X", $0) }.joined(separator: " ")
}

/// The two live frames the projector tests need, built by hand from the wire types.
/// `TestFramesTests` pins these byte for byte.
enum TestFrames {

    static func music(
        requestId: Int,
        header: String,
        title: String,
        artist: String,
        playing: Bool
    ) -> ProjectionFrame.LiveScreen {
        ProjectionFrame.LiveScreen(
            requestId: requestId,
            headerBgColorId: .orange,
            headerText: header,
            headerTextColorId: .pureWhite,
            bodyBgColorId: .orange,
            leftActionIconId: .liveArrowLeft,
            leftActionIconTintColorId: .orange,
            leftActionContentIconId: playing ? .livePause : .livePlay,
            leftActionContentIconTintColorId: .pureWhite,
            leftActionBgColorId: .orangeLight,
            rightActionIconId: .liveArrowRight,
            rightActionIconTintColorId: .orange,
            rightActionContentIconId: .liveNext,
            rightActionContentIconTintColorId: .pureWhite,
            rightActionBgColorId: .orangeLight,
            contentBgColorId: .orangeDark,
            contentIconId: .icNone,
            contentIconTintColorId: nil,
            contentTextLine1: title.isEmpty ? header : title,
            contentTextColorIdLine1: .pureWhite,
            contentTextLine2: artist,
            contentTextColorIdLine2: artist.isEmpty ? nil : .pureWhite
        )
    }

    static func idle(requestId: Int) -> ProjectionFrame.LiveScreen {
        ProjectionFrame.LiveScreen(
            requestId: requestId,
            headerBgColorId: .pureBlack,
            headerText: "",
            headerTextColorId: nil,
            bodyBgColorId: .pureBlack,
            leftActionIconId: .icNone,
            leftActionIconTintColorId: nil,
            leftActionContentIconId: nil,
            leftActionContentIconTintColorId: nil,
            leftActionBgColorId: nil,
            rightActionIconId: .icNone,
            rightActionIconTintColorId: nil,
            rightActionContentIconId: nil,
            rightActionContentIconTintColorId: nil,
            rightActionBgColorId: nil,
            contentBgColorId: .pureBlack,
            contentIconId: .icNone,
            contentIconTintColorId: nil,
            contentTextLine1: "",
            contentTextColorIdLine1: nil,
            contentTextLine2: "",
            contentTextColorIdLine2: nil
        )
    }
}
