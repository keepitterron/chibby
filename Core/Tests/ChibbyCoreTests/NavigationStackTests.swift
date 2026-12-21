// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

/// The double stack seen whole rather than from the top: `snapshot` resolves in the order `peek`
/// does, default stack first and interrupt stack after.
final class NavigationStackTests: XCTestCase {

    func testSnapshotOfAnEmptyStackIsEmpty() {
        XCTAssertEqual([], NavigationStack<String>().snapshot())
    }

    func testSnapshotReturnsTheDefaultStackFromRootToTop() {
        let stack = NavigationStack<String>()
        stack.push("RootMenu")
        stack.push("MusicPage")
        stack.push("VolumePage")

        XCTAssertEqual(["RootMenu", "MusicPage", "VolumePage"], stack.snapshot())
    }

    func testSnapshotPutsTheInterruptStackAfterTheDefaultOne() {
        let stack = NavigationStack<String>()
        stack.push("RootMenu")
        stack.push("MusicPage")
        stack.interrupt("CallPage")

        XCTAssertEqual(["RootMenu", "MusicPage", "CallPage"], stack.snapshot())
        XCTAssertEqual("CallPage", stack.peek(), "The last element of the snapshot is what peek resolves")
    }

    func testSnapshotIsACopy() {
        let stack = NavigationStack<String>()
        stack.push("RootMenu")
        let snapshot = stack.snapshot()

        stack.push("MusicPage")

        XCTAssertEqual(["RootMenu"], snapshot)
        XCTAssertEqual(["RootMenu", "MusicPage"], stack.snapshot())
    }

    func testSnapshotDropsTheInterruptionOnceCleared() {
        let stack = NavigationStack<String>()
        stack.push("RootMenu")
        stack.interrupt("CallPage")

        stack.clearInterrupt()

        XCTAssertEqual(["RootMenu"], stack.snapshot())
    }

    func testInstallRootLandsUnderAnInterruption() {
        let stack = NavigationStack<String>()
        stack.interrupt("CallPage")

        stack.installRoot("RootMenu")

        XCTAssertEqual(["RootMenu", "CallPage"], stack.snapshot())
        XCTAssertEqual("CallPage", stack.peek(), "The interruption still owns the screen")
        XCTAssertTrue(stack.hasRoot, "And there is now something to fall back to")
    }

    func testReplacesTheTopOfTheDefaultStack() {
        let stack = NavigationStack<String>()
        stack.installRoot("root")
        stack.push("dialler")

        stack.replace("live call")

        XCTAssertEqual(["root", "live call"], stack.snapshot())
        XCTAssertEqual(2, stack.size, "The size does not change when swapping the top")
        XCTAssertEqual("live call", stack.peek())
    }

    func testReplacesTheTopOfTheInterruptStackWhileOneIsUp() {
        let stack = NavigationStack<String>()
        stack.installRoot("root")
        stack.push("dialler")
        stack.interrupt("incoming call")

        let displaced = stack.replace("live call")

        XCTAssertEqual("incoming call", displaced)
        XCTAssertEqual(["root", "dialler", "live call"], stack.snapshot())
    }

    func testHandsBackThePageItDisplaced() {
        let stack = NavigationStack<String>()
        stack.installRoot("root")
        stack.push("dialler")

        XCTAssertEqual("dialler", stack.replace("live call"))
    }

    func testPopNeverRemovesTheRoot() {
        let stack = NavigationStack<String>()
        stack.installRoot("root")
        stack.push("music")

        XCTAssertEqual("music", stack.pop())
        XCTAssertNil(stack.pop())
        XCTAssertEqual(["root"], stack.snapshot())
    }

    func testResetToRootDropsEverythingAboveTheRootAndTheInterruption() {
        let stack = NavigationStack<String>()
        stack.installRoot("root")
        stack.push("music")
        stack.push("volume")
        stack.interrupt("call")

        stack.resetToRoot()

        XCTAssertEqual(["root"], stack.snapshot())
        XCTAssertFalse(stack.hasInterrupt)
    }
}

final class PopUpQueueTests: XCTestCase {

    func testHigherPriorityPopUpLeavesFirst() {
        let queue = PopUpQueue()
        queue.enqueue(QueuedPopUp(id: "1", message: "New Message", icon: .incomingMessage, priority: .systemNotification))
        queue.enqueue(QueuedPopUp(id: "2", message: "Incoming Call: Alice", icon: .incomingCall, priority: .incomingCall))

        let first = queue.poll()
        XCTAssertEqual("2", first?.id)
        XCTAssertEqual("Incoming Call: Alice", first?.message)
        XCTAssertEqual("1", queue.poll()?.id)
        XCTAssertNil(queue.poll())
    }

    func testSamePriorityPopUpsCreatedAtTheSameInstantLeaveInArrivalOrder() {
        let queue = PopUpQueue()
        let ids = (1...8).map { "msg-\($0)" }
        let instant = Date(timeIntervalSince1970: 1)
        for id in ids {
            queue.enqueue(QueuedPopUp(id: id, message: id, icon: .incomingMessage, priority: .systemNotification, createdAt: instant))
        }

        var polled: [String] = []
        while let next = queue.poll() { polled.append(next.id) }
        XCTAssertEqual(ids, polled)
    }
}
