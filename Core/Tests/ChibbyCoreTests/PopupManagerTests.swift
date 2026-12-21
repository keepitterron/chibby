// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

/// Modal arbitration: popups by priority, a higher priority one preempting the one on screen while
/// the preempted one waits, and the page underneath coming back when the queue drains.
final class PopupManagerTests: XCTestCase {

    private let clock = ManualClock()
    private let screen = FakeClusterScreen()
    private let restores = Locked(0)

    private func makeManager(mirror: ProjectionMirror = ProjectionMirror()) -> PopupManager {
        let screen = self.screen
        let restores = self.restores
        return PopupManager(
            screen: { screen },
            onRestoreBase: { restores.mutate { $0 += 1 } },
            mirror: mirror,
            clock: clock
        )
    }

    private func popUp(_ id: String, _ priority: PopUpPriority, duration: Duration = .seconds(5)) -> QueuedPopUp {
        QueuedPopUp(id: id, message: id, icon: .incomingMessage, priority: priority, duration: duration)
    }

    private func mountedMirror() -> ProjectionMirror {
        let mirror = ProjectionMirror()
        mirror.publishPage(
            MirrorPage(pageName: "MusicPage", title: "Music", lines: ["Bohemian Rhapsody"], accent: .orange, actions: []),
            trail: ["RootMenu", "MusicPage"]
        )
        return mirror
    }

    func testPresentsAHigherPriorityPopupOverTheActiveOne() async {
        let manager = makeManager()
        let alert = popUp("nav-alert", .navigationAlert)
        let call = popUp("incoming-call", .incomingCall)

        await manager.post(alert)
        await manager.post(call)

        XCTAssertEqual(["nav-alert", "incoming-call"], screen.popUps.map(\.id))
        XCTAssertEqual("incoming-call", manager.activePopUp?.id)
    }

    func testKeepsTheActivePopupWhenALowerPriorityOneArrives() async {
        let manager = makeManager()
        await manager.post(popUp("incoming-call", .incomingCall))
        await manager.post(popUp("nav-alert", .navigationAlert))

        XCTAssertEqual(["incoming-call"], screen.popUps.map(\.id))
        XCTAssertEqual("incoming-call", manager.activePopUp?.id)
    }

    func testPresentsTheQueuedPopupWhenTheActiveOneIsDismissed() async {
        let manager = makeManager()
        await manager.post(popUp("incoming-call", .incomingCall))
        await manager.post(popUp("nav-alert", .navigationAlert))

        await manager.dismissActive()

        XCTAssertEqual("nav-alert", manager.activePopUp?.id)
        XCTAssertEqual(["incoming-call", "nav-alert"], screen.popUps.map(\.id))
    }

    func testRestoresTheBasePageWhenTheQueueDrains() async {
        let manager = makeManager()
        await manager.post(popUp("incoming-call", .incomingCall))

        await manager.dismissActive()

        XCTAssertNil(manager.activePopUp)
        XCTAssertEqual(1, screen.dismissCount)
        XCTAssertEqual(1, restores.value, "The page underneath must be projected again")
    }

    func testConsumesSelectAndBackWhileAModalIsOnScreen() async {
        let manager = makeManager()
        await manager.post(popUp("incoming-call", .incomingCall))

        let consumed = await manager.onInput(.select)

        XCTAssertTrue(consumed, "A modal on screen swallows the handlebar press")
        XCTAssertNil(manager.activePopUp)
    }

    func testSwallowsOtherPressesWithoutDismissing() async {
        let manager = makeManager()
        await manager.post(popUp("incoming-call", .incomingCall))

        let consumed = await manager.onInput(.next)

        XCTAssertTrue(consumed)
        XCTAssertEqual("incoming-call", manager.activePopUp?.id)
    }

    func testIgnoresHandlebarInputWhenNoModalIsOnScreen() async {
        let manager = makeManager()

        let consumed = await manager.onInput(.select)

        XCTAssertFalse(consumed)
        XCTAssertEqual(0, screen.dismissCount)
    }

    func testAutoDismissesTheActivePopUpWhenItsDurationExpires() async {
        let manager = makeManager()
        await manager.post(QueuedPopUp(id: "incoming-call", message: "Alice", icon: .incomingCall, priority: .incomingCall, duration: .seconds(5)))
        XCTAssertEqual("incoming-call", manager.activePopUp?.id)

        await clock.advance(by: .milliseconds(5001))

        await eventually { manager.activePopUp == nil }
        XCTAssertEqual(1, screen.dismissCount, "The dismiss frame must be written once")
        XCTAssertEqual(1, restores.value, "The page underneath must come back")
    }

    /// A process that was suspended past the deadline dismisses the popup on its next wake.
    func testTickCatchesUpAnOverduePopUp() async {
        let manager = makeManager()
        await manager.post(popUp("msg", .systemNotification))

        clock.skip(by: .seconds(6))
        await manager.tick()

        XCTAssertNil(manager.activePopUp)
        XCTAssertEqual(1, restores.value)
    }

    func testAPreemptedPopUpDoesNotExpireTheOneOnScreen() async {
        let manager = makeManager()
        await manager.post(popUp("msg", .systemNotification))
        await clock.advance(by: .seconds(3))
        await manager.post(popUp("call", .incomingCall))

        await clock.advance(by: .seconds(3))

        XCTAssertEqual("call", manager.activePopUp?.id, "The first popup's timer died with its turn on screen")
    }

    // MARK: Mirror

    /// Both zones dismiss: the modal layer treats SELECT and BACK alike, and the mirror cannot
    /// promise what the engine does not do.
    func testPresentMirrorsTheModalWithTwoDismissZones() async {
        let mirror = mountedMirror()
        let manager = makeManager(mirror: mirror)

        await manager.post(QueuedPopUp(id: "incoming-call", message: "Alice", icon: .incomingCall, priority: .incomingCall))

        XCTAssertEqual(
            MirrorPopUp(
                id: "incoming-call",
                message: "Alice",
                icon: .incomingCall,
                priority: .incomingCall,
                actions: [
                    MirrorAction(.dismiss, .back, .left),
                    MirrorAction(.dismiss, .select, .right),
                ]
            ),
            mirror.state.projection?.popUp
        )
    }

    func testDismissActiveDropsTheMirroredModalWhenTheQueueIsEmpty() async {
        let mirror = mountedMirror()
        let manager = makeManager(mirror: mirror)
        await manager.post(QueuedPopUp(id: "call", message: "Alice", icon: .incomingCall))

        await manager.dismissActive()

        XCTAssertNil(mirror.state.projection?.popUp)
    }

    func testDismissActiveMirrorsTheNextQueuedModal() async {
        let mirror = mountedMirror()
        let manager = makeManager(mirror: mirror)
        await manager.post(popUp("incoming-call", .incomingCall))
        await manager.post(popUp("nav-alert", .navigationAlert))

        await manager.dismissActive()

        XCTAssertEqual("nav-alert", mirror.state.projection?.popUp?.id)
    }

    /// In preview there is no screen: the modal lives in the mirror only.
    func testWithNoScreenTheModalLivesInTheMirrorOnly() async {
        let mirror = mountedMirror()
        let manager = PopupManager(screen: { nil }, onRestoreBase: {}, mirror: mirror, clock: clock)

        await manager.post(popUp("msg", .systemNotification))

        XCTAssertEqual("msg", mirror.state.projection?.popUp?.id)
        XCTAssertEqual("msg", manager.activePopUp?.id)
    }
}
