// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class ProjectionMirrorTests: XCTestCase {

    private func page(_ name: String = "MusicPage") -> MirrorPage {
        MirrorPage(pageName: name, title: "Music", lines: ["Bohemian Rhapsody"], accent: .orange, actions: [])
    }

    private func popUp() -> MirrorPopUp {
        MirrorPopUp(id: "call", message: "Alice", icon: .incomingCall, priority: .incomingCall, actions: [])
    }

    private func projection(_ mirror: ProjectionMirror) -> MirrorProjection? {
        mirror.state.projection
    }

    func testStartsIdle() {
        XCTAssertEqual(.idle, ProjectionMirror().state)
    }

    func testPublishClusterOwnsScreenHandsTheScreenToTheBike() {
        let mirror = ProjectionMirror()
        mirror.publishClusterOwnsScreen()
        XCTAssertEqual(.clusterOwnsScreen(handoverPending: false, grantOverdue: false), mirror.state)
        XCTAssertTrue(mirror.state.bikeOwnsScreen)
    }

    func testMarkHandoverRequestedLightsThePendingFlag() {
        let mirror = ProjectionMirror()
        mirror.publishClusterOwnsScreen()
        mirror.markHandoverRequested()
        XCTAssertEqual(.clusterOwnsScreen(handoverPending: true, grantOverdue: false), mirror.state)
    }

    func testMarkHandoverRequestedIsDroppedAnywhereButOnClusterOwnsScreen() {
        let idle = ProjectionMirror()
        idle.markHandoverRequested()
        XCTAssertEqual(.idle, idle.state)

        let projecting = ProjectionMirror()
        projecting.publishPage(page(), trail: ["RootMenu"])
        projecting.markHandoverRequested()
        XCTAssertNotNil(projecting.state.projection)
    }

    func testPublishClusterOwnsScreenKeepsAnOutstandingRequest() {
        let mirror = ProjectionMirror()
        mirror.publishClusterOwnsScreen()
        mirror.markHandoverRequested()

        mirror.publishClusterOwnsScreen()

        XCTAssertEqual(.clusterOwnsScreen(handoverPending: true, grantOverdue: false), mirror.state)
    }

    func testPublishClusterOwnsScreenStartsTheFlagDownFromIdleAndFromProjecting() {
        let fromIdle = ProjectionMirror()
        fromIdle.publishClusterOwnsScreen()
        XCTAssertEqual(.clusterOwnsScreen(handoverPending: false, grantOverdue: false), fromIdle.state)

        let fromProjecting = ProjectionMirror()
        fromProjecting.publishPage(page(), trail: ["RootMenu"])
        fromProjecting.publishClusterOwnsScreen()
        XCTAssertEqual(.clusterOwnsScreen(handoverPending: false, grantOverdue: false), fromProjecting.state)
    }

    func testPublishHandoverDeniedClearsAPendingHandover() {
        let mirror = ProjectionMirror()
        mirror.publishClusterOwnsScreen()
        mirror.markHandoverRequested()

        mirror.publishHandoverDenied()

        XCTAssertEqual(.clusterOwnsScreen(handoverPending: false, grantOverdue: false), mirror.state)
    }

    func testPublishHandoverDeniedPutsTheScreenOnTheBikeFromAnyState() {
        let mirror = ProjectionMirror()
        mirror.publishHandoverDenied()
        XCTAssertEqual(.clusterOwnsScreen(handoverPending: false, grantOverdue: false), mirror.state)
    }

    func testPublishGrantOverdueHandsTheButtonBack() {
        let mirror = ProjectionMirror()
        mirror.publishClusterOwnsScreen()
        mirror.markHandoverRequested()

        mirror.publishGrantOverdue()

        XCTAssertEqual(.clusterOwnsScreen(handoverPending: false, grantOverdue: true), mirror.state)
    }

    func testPublishClusterOwnsScreenKeepsAnOverdueGrant() {
        let mirror = ProjectionMirror()
        mirror.publishClusterOwnsScreen()
        mirror.publishGrantOverdue()

        mirror.publishClusterOwnsScreen()

        XCTAssertEqual(.clusterOwnsScreen(handoverPending: false, grantOverdue: true), mirror.state)
    }

    func testANewRequestStartsWithNoOverdueGrant() {
        let mirror = ProjectionMirror()
        mirror.publishClusterOwnsScreen()
        mirror.publishGrantOverdue()

        mirror.markHandoverRequested()

        XCTAssertEqual(.clusterOwnsScreen(handoverPending: true, grantOverdue: false), mirror.state)
    }

    func testPublishGrantOverdueIsDroppedAnywhereButOnClusterOwnsScreen() {
        let idle = ProjectionMirror()
        idle.publishGrantOverdue()
        XCTAssertEqual(.idle, idle.state)

        let projecting = ProjectionMirror()
        projecting.publishPage(page(), trail: [])
        let before = projecting.state
        projecting.publishGrantOverdue()
        XCTAssertEqual(before, projecting.state)
    }

    func testAPageMountedAfterAnOverdueGrantLeavesNoTraceOfIt() {
        let mirror = ProjectionMirror()
        mirror.publishClusterOwnsScreen()
        mirror.publishGrantOverdue()

        mirror.publishPage(page(), trail: [])
        mirror.publishClusterOwnsScreen()

        XCTAssertEqual(.clusterOwnsScreen(handoverPending: false, grantOverdue: false), mirror.state)
    }

    func testPublishPageMountsThePageInFlightWithItsTrail() {
        let mirror = ProjectionMirror()

        let token = mirror.publishPage(page(), trail: ["RootMenu", "MusicPage"])

        XCTAssertEqual(1, token)
        XCTAssertEqual(
            .projecting(MirrorProjection(page: page(), trail: ["RootMenu", "MusicPage"], delivery: .inFlight, renderToken: 1)),
            mirror.state
        )
    }

    func testPublishPageCarriesTheIndicatorsOverAndResetsTheDelivery() {
        let mirror = ProjectionMirror()
        mirror.publishPage(page(), trail: ["RootMenu"])
        mirror.publishIndicators([.music])
        mirror.publishDelivery(1, .confirmed)

        mirror.publishPage(page("VolumePage"), trail: ["RootMenu", "VolumePage"])

        let state = projection(mirror)
        XCTAssertEqual("VolumePage", state?.page.pageName)
        XCTAssertEqual([.music], state?.indicators)
        XCTAssertEqual(.inFlight, state?.delivery, "A fresh frame is in flight until the dash answers")
    }

    func testTheFirstPageMountsWithTheIndicatorsLitBeforeIt() {
        let owned = ProjectionMirror()
        owned.publishClusterOwnsScreen()
        for mirror in [ProjectionMirror(), owned] {
            mirror.publishIndicators([.music])
            mirror.publishPage(page(), trail: ["RootMenu"])
            XCTAssertEqual([.music], projection(mirror)?.indicators)
        }
    }

    func testAPageAfterClearStartsWithNoIndicators() {
        let mirror = ProjectionMirror()
        mirror.publishIndicators([.music])
        mirror.clear()

        mirror.publishPage(page(), trail: ["RootMenu"])

        XCTAssertEqual([], projection(mirror)?.indicators)
    }

    func testClearReturnsToIdle() {
        let mirror = ProjectionMirror()
        mirror.publishPage(page(), trail: ["RootMenu"])
        mirror.clear()
        XCTAssertEqual(.idle, mirror.state)
    }

    func testDeliveryPopUpAndIndicatorsAreDroppedWhileNoPageIsMounted() {
        let owned = ProjectionMirror()
        owned.publishClusterOwnsScreen()
        for mirror in [ProjectionMirror(), owned] {
            let before = mirror.state
            mirror.publishDelivery(1, .confirmed)
            mirror.publishPopUp(popUp())
            mirror.publishIndicators([.phone])
            XCTAssertEqual(before, mirror.state, "Only publishPage mounts a page")
        }
    }

    func testPublishDeliveryMarksTheMountedPage() {
        let mirror = ProjectionMirror()
        mirror.publishPage(page(), trail: ["RootMenu"])

        mirror.publishDelivery(1, .rejected(status: 2, errorPosition: 7))

        XCTAssertEqual(.rejected(status: 2, errorPosition: 7), projection(mirror)?.delivery)
        XCTAssertEqual(page(), projection(mirror)?.page, "A rejected frame leaves the mirror painted and stale")
    }

    func testPublishDeliveryForAnOlderRenderIsDropped() {
        let mirror = ProjectionMirror()
        let first = mirror.publishPage(page(), trail: ["RootMenu"])
        mirror.publishPage(page("VolumePage"), trail: ["RootMenu", "VolumePage"])

        mirror.publishDelivery(first, .confirmed)

        XCTAssertEqual(.inFlight, projection(mirror)?.delivery)
    }

    func testPublishPopUpRaisesAndDropsTheModalLayer() {
        let mirror = ProjectionMirror()
        mirror.publishPage(page(), trail: ["RootMenu"])

        mirror.publishPopUp(popUp())
        XCTAssertEqual(popUp(), projection(mirror)?.popUp)

        mirror.publishPopUp(nil)
        XCTAssertNil(projection(mirror)?.popUp)
    }

    func testPublishIndicatorsReplacesTheWholeSet() {
        let mirror = ProjectionMirror()
        mirror.publishPage(page(), trail: ["RootMenu"])

        mirror.publishIndicators([.music, .mute])
        mirror.publishIndicators([.navigation])

        XCTAssertEqual([.navigation], projection(mirror)?.indicators)
    }

    func testUpdatesStartWithTheCurrentStateAndSkipRepeats() async {
        let mirror = ProjectionMirror()
        let log = StreamLog(mirror.updates())
        mirror.publishClusterOwnsScreen()
        mirror.publishClusterOwnsScreen()
        mirror.publishPage(page(), trail: [])

        await eventually { log.all.count == 3 }
        await settle()
        XCTAssertEqual(3, log.all.count)
        XCTAssertEqual(.idle, log.all.first)
    }

    // MARK: Delivery mapping

    func testAReceiptConfirmsTheFrame() {
        XCTAssertEqual(.confirmed, MirrorDelivery.of(.success(())))
    }

    func testAReceiptOnAnAssumedGrantDoesNotClaimTheDashShowsTheFrame() {
        XCTAssertEqual(.handoverUnconfirmed, MirrorDelivery.of(.success(()), handoverConfirmed: false))
    }

    func testAFailureOnAnAssumedGrantIsTheSameFailure() {
        XCTAssertEqual(
            .rejected(status: 0x0C, errorPosition: 7),
            MirrorDelivery.of(.failure(ProjectionRejectedError(status: 0x0C, errorPosition: 7)), handoverConfirmed: false)
        )
    }

    func testARejectionCarriesTheStatusAndTheErrorPositionThrough() {
        XCTAssertEqual(
            .rejected(status: 3, errorPosition: 12),
            MirrorDelivery.of(.failure(ProjectionRejectedError(status: 3, errorPosition: 12)))
        )
    }

    func testATimeoutIsATimeout() {
        XCTAssertEqual(.timedOut, MirrorDelivery.of(.failure(ProjectionTimeoutError(commandId: .mysteryBox, requestId: 1))))
    }

    func testAnyOtherFailureReadsAsATimeout() {
        XCTAssertEqual(.timedOut, MirrorDelivery.of(.failure(DashSessionError.stopped)))
    }
}
