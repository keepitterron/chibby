// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

/// Engine loop wiring: the root carousel is mounted and projected, presses move the stack, nothing
/// is written while the bike owns the screen and the page comes back with the grant.
final class BaseStateManagerTests: XCTestCase {

    private let clock = ManualClock()
    private let mirror = ProjectionMirror()
    private let english = EnglishClusterText()

    private func makeManager(
        _ screen: FakeClusterScreen? = nil,
        musicPage: (any PageProvider)? = nil,
        interrupts: any InterruptSource = NoInterruptions(),
        rootsBuilt: Locked<Int> = Locked(0)
    ) -> BaseStateManager {
        let english = self.english
        return BaseStateManager(
            rootPageFactory: {
                rootsBuilt.mutate { $0 += 1 }
                return RootMenuPageProvider(
                    music: nil,
                    weather: nil,
                    pageFactory: { item in
                        if item == .music, let musicPage { return musicPage }
                        return StubPage("stub")
                    },
                    copy: english
                )
            },
            mirror: mirror,
            clock: clock,
            interruptSource: interrupts
        )
    }

    private func press(_ manager: BaseStateManager, _ functionId: FunctionId) async {
        await manager.press(functionId, sequence: manager.nextPressSequence())
    }

    private func menuHeader(_ frame: PageFrame?) -> String? {
        frame?.menu?.headerText
    }

    private func title(_ item: RootMenuItem) -> String {
        english.resolve(item.title)
    }

    private var musicIndex: Int { RootMenuItem.allCases.firstIndex(of: .music)! }

    private func openMusic(_ manager: BaseStateManager) async {
        for _ in 0..<musicIndex { await press(manager, .next) }
        await press(manager, .select)
    }

    private func grant(_ screen: FakeClusterScreen, _ grant: ScreenGrant, _ manager: BaseStateManager) async {
        screen.screenGrant = grant
        await manager.refreshGrant()
    }

    private var projection: MirrorProjection? { mirror.state.projection }

    // MARK: Navigation

    func testProjectsTheRootMenuFrameWhenTheScreenIsGranted() async {
        let screen = FakeClusterScreen()
        let manager = makeManager(screen)

        await manager.start(.dash(screen), resetStack: true)

        XCTAssertEqual(1, manager.stack.size, "Root menu must be mounted on the default stack")
        XCTAssertEqual(1, screen.frames.count)
        XCTAssertEqual(title(RootMenuItem.allCases[0]), menuHeader(screen.frames.first), "Cold start projects a menu frame")
    }

    func testReprojectsTheMenuWhenTheCursorMoves() async {
        let screen = FakeClusterScreen()
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)

        await press(manager, .next)

        XCTAssertEqual(2, screen.frames.count)
        XCTAssertEqual(title(RootMenuItem.allCases[1]), menuHeader(screen.frames.last))
    }

    func testPushesTheMusicPageWhenSelectIsPressedOnTheMusicEntry() async {
        let screen = FakeClusterScreen()
        let manager = makeManager(screen, musicPage: StubPage("music"))
        await manager.start(.dash(screen), resetStack: true)

        await openMusic(manager)

        XCTAssertEqual(2, manager.stack.size, "Music page must be stacked over the root menu")
        XCTAssertNotNil(screen.frames.last?.live)
    }

    func testPopsBackToTheRootPageWhenBackIsPressed() async {
        let screen = FakeClusterScreen()
        let manager = makeManager(screen, musicPage: StubPage("music", action: .pop))
        await manager.start(.dash(screen), resetStack: true)
        await openMusic(manager)

        await press(manager, .back)

        XCTAssertEqual(1, manager.stack.size)
        XCTAssertNotNil(screen.frames.last?.menu)
    }

    func testWritesNothingWhileTheBikeOwnsTheScreen() async {
        let screen = FakeClusterScreen()
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)
        let projectedWhileGranted = screen.frames.count

        await grant(screen, .none, manager)
        await press(manager, .next)
        await press(manager, .next)

        XCTAssertEqual(projectedWhileGranted, screen.frames.count, "No frame may be written while the bike owns the screen")
    }

    func testRegeneratesTheCurrentFrameWhenTheScreenComesBack() async {
        let screen = FakeClusterScreen()
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)
        await press(manager, .next)
        await grant(screen, .none, manager)
        let before = screen.frames.count

        await grant(screen, .confirmed, manager)

        XCTAssertEqual(before + 1, screen.frames.count)
        XCTAssertEqual(title(RootMenuItem.allCases[1]), menuHeader(screen.frames.last), "The cursor survives the trip")
    }

    func testAssignsAFreshRequestIdToEveryFrame() async {
        let screen = FakeClusterScreen()
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)
        await press(manager, .next)
        await press(manager, .next)

        let ids = screen.frames.map(\.requestId)
        XCTAssertEqual(ids.count, Set(ids).count)
        XCTAssertTrue(ids.allSatisfy { (1...255).contains($0) })
    }

    /// A page that declares `discard` does not outlive the interruption that covered it.
    func testWithdrawingAnInterruptionDiscardsATransientBasePage() async {
        let screen = FakeClusterScreen()
        let interrupts = ManualInterrupts()
        let manager = makeManager(screen, musicPage: StubPage("dial", resume: .discard), interrupts: interrupts)
        await manager.start(.dash(screen), resetStack: true)
        await eventually { interrupts.subscribers == 1 }
        await openMusic(manager)

        interrupts.claim(StubPage("Call"))
        await eventually { manager.stack.peek()?.name == "Call" }
        interrupts.claim(nil)

        await eventually { manager.stack.peek()?.name == "RootMenu" }
    }

    // MARK: Grant

    func testMountsTheRootAndHoldsItsFrameUntilTheGrant() async {
        let screen = FakeClusterScreen(grant: .none)
        let manager = makeManager(screen)

        await manager.start(.dash(screen), resetStack: true)

        XCTAssertEqual(1, manager.stack.size)
        XCTAssertEqual(0, screen.frames.count)
        XCTAssertNotNil(screen.held?.menu, "The screen keeps the frame for the grant")
        XCTAssertEqual(.clusterOwnsScreen(handoverPending: false, grantOverdue: false), mirror.state)
    }

    func testPressesAreRefusedWhileTheBikeOwnsTheScreen() async {
        let screen = FakeClusterScreen(grant: .none)
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)

        let delivered = await manager.press(.next, sequence: manager.nextPressSequence())

        XCTAssertFalse(delivered)
    }

    func testMountsTheRootAndProjectsWhenTheGrantIsAssumed() async {
        let screen = FakeClusterScreen(grant: .none)
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)

        await grant(screen, .assumed, manager)

        XCTAssertEqual(1, manager.stack.size)
        XCTAssertNotNil(screen.frames.single?.menu)
    }

    func testAHandlebarPressMovesThePageWhileTheGrantIsAssumed() async {
        let screen = FakeClusterScreen(grant: .none)
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)
        await grant(screen, .assumed, manager)

        await press(manager, .next)

        XCTAssertEqual(title(RootMenuItem.allCases[1]), menuHeader(screen.frames.last))
    }

    /// The confirmation re-projects the page the rider is on; it does not start over.
    func testTheConfirmationReprojectsTheCurrentPageWithoutMountingTheRootAgain() async {
        let screen = FakeClusterScreen(grant: .none)
        let roots = Locked(0)
        let manager = makeManager(screen, rootsBuilt: roots)
        await manager.start(.dash(screen), resetStack: true)
        await grant(screen, .assumed, manager)
        await press(manager, .next)
        let root = manager.stack.peek()
        let writtenBlind = screen.frames.count

        await grant(screen, .confirmed, manager)

        XCTAssertEqual(1, roots.value, "The root is mounted once per session")
        XCTAssertTrue(root === manager.stack.peek(), "Same page instance, same cursor")
        XCTAssertEqual(writtenBlind + 1, screen.frames.count, "Exactly one frame for the confirmation")
        XCTAssertEqual(title(RootMenuItem.allCases[1]), menuHeader(screen.frames.last))
    }

    func testAnOrdinaryGrantNeverInvalidatesTheShownBase() async {
        let screen = FakeClusterScreen(grant: .none)
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)

        await grant(screen, .confirmed, manager)
        await grant(screen, .none, manager)
        await grant(screen, .confirmed, manager)

        XCTAssertEqual(0, screen.invalidations)
    }

    func testTheBikeTakingTheScreenAfterTheConfirmationStopsWritesAsAlways() async {
        let screen = FakeClusterScreen(grant: .none)
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)
        await grant(screen, .assumed, manager)
        await grant(screen, .confirmed, manager)
        let written = screen.frames.count

        await grant(screen, .none, manager)
        await press(manager, .next)

        XCTAssertEqual(written, screen.frames.count)
        XCTAssertEqual(.clusterOwnsScreen(handoverPending: false, grantOverdue: false), mirror.state)
    }

    func testTheMirrorSaysTheHandoverIsUnconfirmedUntilTheConfirmation() async {
        let screen = FakeClusterScreen(grant: .none)
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)

        await grant(screen, .assumed, manager)
        XCTAssertEqual(.handoverUnconfirmed, projection?.delivery)

        await grant(screen, .confirmed, manager)
        XCTAssertEqual(.confirmed, projection?.delivery)
    }

    func testARejectionOnAnAssumedGrantIsStillARejection() async {
        let screen = FakeClusterScreen(grant: .none)
        screen.fail(with: ProjectionRejectedError(status: 0x0C, errorPosition: 7))
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)

        await grant(screen, .assumed, manager)

        XCTAssertEqual(.rejected(status: 0x0C, errorPosition: 7), projection?.delivery)
    }

    /// A grant that moved without an event (assumed after silence) is caught by the tick.
    func testTickFollowsAGrantThatMovedSilently() async {
        let screen = FakeClusterScreen(grant: .none)
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)

        screen.screenGrant = .assumed
        await manager.tick()

        XCTAssertEqual(1, screen.frames.count)
    }

    // MARK: Mirror

    func testTheBikeTakingTheScreenHandsTheMirrorBackAndWritesNoFrame() async {
        let screen = FakeClusterScreen()
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)
        let written = screen.frames.count

        await grant(screen, .none, manager)

        XCTAssertEqual(.clusterOwnsScreen(handoverPending: false, grantOverdue: false), mirror.state)
        XCTAssertEqual(written, screen.frames.count)

        await grant(screen, .confirmed, manager)
        XCTAssertEqual("RootMenu", projection?.page.pageName)
    }

    func testProjectingMountsTheMirroredPageWithTheTrailOfTheWholeStack() async {
        let screen = FakeClusterScreen()
        let manager = makeManager(screen, musicPage: StubPage("MusicPage"))
        await manager.start(.dash(screen), resetStack: true)

        await openMusic(manager)

        XCTAssertEqual("MusicPage", projection?.page.pageName)
        XCTAssertEqual(["RootMenu", "MusicPage"], projection?.trail)
    }

    func testThePageIsMirroredBeforeTheWriteAndTheVerdictAfterIt() async {
        let screen = FakeClusterScreen()
        let observed = Locked<[String]>([])
        let mirror = self.mirror
        screen.beforeWrite.mutate {
            $0 = {
                let line = mirror.state.projection.map { "mounted:\($0.page.pageName)/\($0.delivery)" } ?? "notMounted"
                observed.mutate { $0.append(line) }
            }
        }
        let manager = makeManager(screen)

        await manager.start(.dash(screen), resetStack: true)

        XCTAssertEqual(["mounted:RootMenu/inFlight"], observed.value)
        XCTAssertEqual(.confirmed, projection?.delivery)
    }

    func testARejectedFrameLeavesTheMirrorPaintedAndMarkedStale() async {
        let screen = FakeClusterScreen()
        screen.fail(with: ProjectionRejectedError(status: 2, errorPosition: 7))
        let manager = makeManager(screen)

        await manager.start(.dash(screen), resetStack: true)

        XCTAssertEqual("RootMenu", projection?.page.pageName)
        XCTAssertEqual(.rejected(status: 2, errorPosition: 7), projection?.delivery)
    }

    func testTheStatusBarFeedsTheMirrorAndStopsWithTheEngine() async {
        let screen = FakeClusterScreen()
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)

        screen.activeIndicators = [.music]
        await manager.tick()
        XCTAssertEqual([.music], projection?.indicators)

        await manager.stop()
        screen.activeIndicators = [.navigation]
        await manager.tick()
        XCTAssertEqual(.idle, mirror.state, "No session, no mirror")
    }

    func testStopLeavesTheMirrorIdle() async {
        let screen = FakeClusterScreen()
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)

        await manager.stop()

        XCTAssertEqual(.idle, mirror.state)
    }

    /// A tap on the mirror is indistinguishable from a handlebar press: same path, same frame.
    func testAPressFromTheMirrorTravelsTheSamePathAsOneFromTheHandlebar() async {
        let fromHandlebar = FakeClusterScreen()
        let handlebar = makeManager(fromHandlebar)
        await handlebar.start(.dash(fromHandlebar), resetStack: true)
        await press(handlebar, .next)

        let fromMirror = FakeClusterScreen()
        let tapped = makeManager(fromMirror)
        await tapped.start(.dash(fromMirror), resetStack: true)
        let token = mirror.state.projection?.renderToken
        await tapped.press(.next, sequence: tapped.nextPressSequence(), renderToken: token)

        XCTAssertEqual(fromHandlebar.frames.map { menuHeader($0) }, fromMirror.frames.map { menuHeader($0) })
    }

    func testAMirrorPressTargetingAPreviousRenderIsDropped() async {
        let screen = FakeClusterScreen()
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)
        let old = projection
        await manager.invalidate()
        let current = projection

        await manager.press(.next, sequence: manager.nextPressSequence(), renderToken: old?.renderToken)
        XCTAssertEqual(current, projection)

        await manager.press(.next, sequence: manager.nextPressSequence(), renderToken: current?.renderToken)
        XCTAssertNotEqual(current, projection)
    }

    // MARK: Preview

    func testPreviewRendersIntoTheMirrorOnly() async {
        let manager = makeManager(musicPage: StubPage("MusicPage"))

        await manager.start(.preview, resetStack: true)
        XCTAssertEqual("RootMenu", projection?.page.pageName)
        XCTAssertEqual(.preview, projection?.delivery)
        XCTAssertTrue(mirror.state.isPreview)

        await openMusic(manager)
        XCTAssertEqual("MusicPage", projection?.page.pageName)
        XCTAssertEqual(.preview, projection?.delivery)
    }

    // MARK: Interruptions

    private func startWithInterrupts(_ screen: FakeClusterScreen, _ interrupts: ManualInterrupts) async -> BaseStateManager {
        let manager = makeManager(screen, interrupts: interrupts)
        await manager.start(.dash(screen), resetStack: true)
        await eventually { interrupts.subscribers == 1 }
        return manager
    }

    func testAnInterruptionIsMountedOnTheInterruptStackAndProjected() async {
        let screen = FakeClusterScreen()
        let interrupts = ManualInterrupts()
        let manager = await startWithInterrupts(screen, interrupts)
        let before = screen.frames.count

        interrupts.claim(StubPage("CallPage"))

        await eventually { manager.stack.hasInterrupt && screen.frames.count == before + 1 }
        await eventually { self.projection?.page.pageName == "CallPage" }
        XCTAssertEqual(["RootMenu", "CallPage"], projection?.trail)
    }

    func testTheSameInterruptionAgainRedrawsInsteadOfMountingASecondCopy() async {
        let screen = FakeClusterScreen()
        let interrupts = ManualInterrupts()
        let manager = await startWithInterrupts(screen, interrupts)
        let call = StubPage("CallPage")
        interrupts.claim(call)
        await eventually { manager.stack.hasInterrupt }
        await manager.settle()
        let size = manager.stack.size
        let renders = call.renders.value

        interrupts.claim(call)

        await eventually("But it does redraw") { call.renders.value > renders }
        XCTAssertEqual(size, manager.stack.size, "No second copy")
    }

    func testADifferentClaimantReplacesTheInterruption() async {
        let screen = FakeClusterScreen()
        let interrupts = ManualInterrupts()
        let manager = await startWithInterrupts(screen, interrupts)
        interrupts.claim(StubPage("MessagePromptPage"))
        await eventually { manager.stack.hasInterrupt }
        let size = manager.stack.size

        interrupts.claim(StubPage("CallPage"))

        await eventually { manager.stack.peek()?.name == "CallPage" }
        XCTAssertEqual(size, manager.stack.size, "The second claim replaces the first, it does not bury it")
    }

    func testReplacingAClaimantDropsTheSubpagesItHadPushed() async {
        let screen = FakeClusterScreen()
        let interrupts = ManualInterrupts()
        let manager = await startWithInterrupts(screen, interrupts)
        let prompt = StubPage("MessagePromptPage", action: .next(StubPage("MessagePage")))
        interrupts.claim(prompt)
        await eventually { manager.stack.peek()?.name == "MessagePromptPage" }
        await manager.settle()
        await press(manager, .select)
        XCTAssertEqual("MessagePage", manager.stack.peek()?.name)

        interrupts.claim(StubPage("CallPage", action: .pop))
        await eventually { manager.stack.peek()?.name == "CallPage" }
        await manager.settle()
        await press(manager, .back)

        XCTAssertEqual("RootMenu", manager.stack.peek()?.name, "BACK off the call lands on the root menu")
    }

    func testASubpagePushedFromAnInterruptionStaysOnTheInterruptStack() async {
        let screen = FakeClusterScreen()
        let interrupts = ManualInterrupts()
        let manager = await startWithInterrupts(screen, interrupts)
        interrupts.claim(StubPage("MessagePromptPage", action: .next(StubPage("MessagePage"))))
        await eventually { manager.stack.hasInterrupt }
        await manager.settle()

        await press(manager, .select)

        XCTAssertTrue(manager.stack.hasInterrupt)
        XCTAssertEqual("MessagePage", manager.stack.peek()?.name)
    }

    func testWithdrawingAnInterruptionGivesBackThePageUnderneath() async {
        let screen = FakeClusterScreen()
        let interrupts = ManualInterrupts()
        let manager = await startWithInterrupts(screen, interrupts)
        interrupts.claim(StubPage("CallPage"))
        await eventually { manager.stack.hasInterrupt }

        interrupts.claim(nil)

        await eventually { !manager.stack.hasInterrupt }
        await manager.settle()
        XCTAssertNotNil(screen.frames.last?.menu, "The root menu comes back on its own")
    }

    func testAnInterruptionRaisedWhileTheBikeOwnsTheScreenIsMountedWithoutWriting() async {
        let screen = FakeClusterScreen(grant: .none)
        let interrupts = ManualInterrupts()
        let manager = await startWithInterrupts(screen, interrupts)

        interrupts.claim(StubPage("CallPage"))
        await eventually { manager.stack.hasInterrupt }
        await manager.settle()
        XCTAssertEqual(0, screen.frames.count, "Nothing is written while the bike owns the screen")

        await grant(screen, .confirmed, manager)
        XCTAssertNotNil(screen.frames.last?.live)
    }

    func testTheInterruptingPageIsTheOneThatReceivesThePress() async {
        let screen = FakeClusterScreen()
        let interrupts = ManualInterrupts()
        let manager = await startWithInterrupts(screen, interrupts)
        let call = StubPage("CallPage")
        interrupts.claim(call)
        await eventually { manager.stack.hasInterrupt }
        await manager.settle()

        await press(manager, .select)

        XCTAssertEqual([.select], call.presses.value)
    }

    /// A press stamped before an interruption was mounted never reaches it.
    func testAQueuedPressCannotReachANewInterruption() async {
        let screen = FakeClusterScreen()
        let interrupts = ManualInterrupts()
        let manager = await startWithInterrupts(screen, interrupts)
        let crash = StubPage("Crash")
        let stale = manager.nextPressSequence()
        interrupts.claim(crash)
        await eventually { manager.stack.hasInterrupt }
        await manager.settle()

        await manager.press(.select, sequence: stale)
        XCTAssertEqual([], crash.presses.value)

        await press(manager, .select)
        XCTAssertEqual([.select], crash.presses.value)
    }

    func testStopCancelsTheInterruptCollector() async {
        let screen = FakeClusterScreen()
        let interrupts = ManualInterrupts()
        let manager = await startWithInterrupts(screen, interrupts)
        await manager.stop()
        let written = screen.frames.count

        interrupts.claim(StubPage("CallPage"))
        await settle()
        await manager.settle()

        XCTAssertEqual(written, screen.frames.count)
        XCTAssertFalse(manager.stack.hasInterrupt)
    }

    // MARK: Popups

    func testAPopUpExpiryRestoresThePageUnderneath() async {
        let screen = FakeClusterScreen()
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)
        await manager.postPopUp(QueuedPopUp(id: "msg", message: "Hi", icon: .incomingMessage, duration: .seconds(5)))
        let written = screen.frames.count

        await clock.advance(by: .seconds(6))

        await eventually { manager.popupManager.activePopUp == nil }
        await manager.settle()
        XCTAssertEqual(1, screen.dismissCount)
        XCTAssertEqual(written + 1, screen.frames.count)
    }

    func testAPressWhileAPopUpIsUpDismissesItInsteadOfReachingThePage() async {
        let screen = FakeClusterScreen()
        let manager = makeManager(screen)
        await manager.start(.dash(screen), resetStack: true)
        await manager.postPopUp(QueuedPopUp(id: "msg", message: "Hi", icon: .incomingMessage))

        await press(manager, .select)

        XCTAssertNil(manager.popupManager.activePopUp)
        XCTAssertEqual(1, manager.stack.size, "SELECT did not open the entry")
    }
}

private extension Array {
    var single: Element? { count == 1 ? first : nil }
}
