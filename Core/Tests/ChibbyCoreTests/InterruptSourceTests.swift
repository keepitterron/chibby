// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

/// Who wins when two sources want the screen: the first source given outranks the ones after it.
final class PriorityInterruptSourceTests: XCTestCase {

    private let high = ManualInterrupts()
    private let low = ManualInterrupts()
    private let call = StubPage("CallPage")
    private let message = StubPage("MessagePage")

    private func collect(_ source: any InterruptSource) async -> StreamLog<String?> {
        let names = AsyncStream<String?> { continuation in
            let task = Task {
                for await claim in source.interrupting() { continuation.yield(claim?.name) }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        let log = StreamLog(names)
        await eventually { self.high.subscribers == 1 && self.low.subscribers == 1 }
        return log
    }

    func testClaimsNothingWhileNobodyDoes() async {
        let log = await collect(PriorityInterruptSource([high, low]))
        await settle()
        XCTAssertNil(log.all.compactMap { $0 }.last, "An idle session claims nothing")
    }

    func testALowClaimAloneTakesTheScreen() async {
        let log = await collect(PriorityInterruptSource([high, low]))

        low.claim(message)

        await eventually { log.all.last == "MessagePage" }
    }

    func testAHighClaimOutranksALowOne() async {
        let log = await collect(PriorityInterruptSource([high, low]))

        low.claim(message)
        high.claim(call)

        await eventually { log.all.last == "CallPage" }
    }

    func testTheLowClaimSurfacesOnceTheHighOneEnds() async {
        let log = await collect(PriorityInterruptSource([high, low]))

        low.claim(message)
        high.claim(call)
        await eventually { log.all.last == "CallPage" }
        high.claim(nil)

        await eventually { log.all.last == "MessagePage" }
    }

    func testStillEmitsWhenComposedWithASourceThatNeverEmits() async {
        let composite = combineInterruptSources(NoInterruptions(), low)
        let names = StreamLog(AsyncStream<String?> { continuation in
            let task = Task {
                for await claim in composite.interrupting() { continuation.yield(claim?.name) }
            }
            continuation.onTermination = { _ in task.cancel() }
        })
        await eventually { self.low.subscribers == 1 }

        low.claim(message)

        await eventually("A silent source must not mute the composite") { names.all.last == "MessagePage" }
    }

    func testRepeatsTheSameInstanceSoTheEngineCanRedraw() async {
        let log = await collect(PriorityInterruptSource([high, low]))

        high.claim(call)
        high.claim(call)

        await eventually { log.all.filter { $0 == "CallPage" }.count == 2 }
    }
}

final class MusicEntryTests: XCTestCase {

    private let livePage = StubPage("LiveMusic")
    private let loadingPage = StubPage("LoadingMusic")

    func testReturnsTheLoadingPageWhenNotPlaying() {
        XCTAssertTrue(musicEntryPage(isPlaying: false, livePage: { livePage }, loadingPage: { loadingPage }) === loadingPage)
    }

    func testReturnsTheLivePageWhenPlaying() {
        XCTAssertTrue(musicEntryPage(isPlaying: true, livePage: { livePage }, loadingPage: { loadingPage }) === livePage)
    }

    func testBuildsOnlyThePageItOpens() {
        var liveBuilt = 0
        var loadingBuilt = 0

        _ = musicEntryPage(
            isPlaying: false,
            livePage: { liveBuilt += 1; return livePage },
            loadingPage: { loadingBuilt += 1; return loadingPage }
        )

        XCTAssertEqual(0, liveBuilt)
        XCTAssertEqual(1, loadingBuilt)
    }
}
