// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

/// The whole dash UI end to end: preview with no bike, then a session against a scripted dash.
final class DashEngineTests: XCTestCase {

    private let clock = ManualClock()

    private func makeSession(_ dash: FakeDash) -> DashSession {
        let session = DashSession(writeControlPoint: dash.write, clock: clock)
        dash.deliver { [weak session] in session?.receive(controlPointNotification: $0) }
        return session
    }

    /// The header text of a base screen frame.
    private func header(_ frame: Data) -> String {
        let bytes = [UInt8](frame)
        let length = Int(bytes[3])
        return String(decoding: bytes[4..<(4 + length)], as: UTF8.self)
    }

    /// The body type of a base screen frame: 0x01 menu, 0x02 live screen.
    private func bodyType(_ frame: Data) -> UInt8 {
        let bytes = [UInt8](frame)
        return bytes[4 + Int(bytes[3]) + 1]
    }

    private func contains(_ frame: Data, _ text: String) -> Bool {
        frame.range(of: Data(text.utf8)) != nil
    }

    private func page(_ engine: DashEngine) -> MirrorPage? {
        engine.mirrorState.page
    }

    private func handlebar(_ session: DashSession, _ code: UInt8) {
        session.receive(functionNotification: Data([code]))
    }

    func testPreviewThenSessionThenPreviewAgain() async {
        let dash = FakeDash()
        let music = FakeMusic(playing: false, title: "Starboy", artist: "The Weeknd")
        let weather = FakeWeather(viGo)
        let engine = DashEngine(musicControl: music, weather: weather, clock: clock)
        let updates = StreamLog(engine.mirrorUpdates())

        // Preview, no bike: the pages render into the mirror only.
        await engine.settle()
        XCTAssertEqual("RootMenu", page(engine)?.pageName)
        XCTAssertEqual("Weather", page(engine)?.title)
        XCTAssertTrue(engine.mirrorState.isPreview)
        XCTAssertEqual(.preview, engine.mirrorState.projection?.delivery)
        XCTAssertEqual(["21°C"], page(engine)?.lines)

        engine.press(.next)
        await engine.settle()
        XCTAssertEqual("Music", page(engine)?.title)
        XCTAssertEqual(MirrorMenuPosition(index: 1, count: 2), page(engine)?.menuPosition, "No volume entry without a volume control")

        engine.press(.select)
        await engine.settle()
        XCTAssertEqual("MusicPage", page(engine)?.pageName)
        XCTAssertEqual(["RootMenu", "MusicPage"], engine.mirrorState.projection?.trail)
        XCTAssertEqual(["Starboy", "The Weeknd"], page(engine)?.lines)

        // A tap on a mirror zone with the render it was made on.
        let projection = engine.mirrorState.projection!
        engine.press(projection.page.action(at: .header)!, on: projection)
        await engine.settle()
        XCTAssertEqual("RootMenu", page(engine)?.pageName)
        XCTAssertTrue(dash.writes.isEmpty)

        // Attach: the session asked for the screen and the bike still shows its own.
        let session = makeSession(dash)
        await session.start()
        engine.attach(session: session)
        await engine.settle()
        XCTAssertTrue(engine.mirrorState.bikeOwnsScreen)
        XCTAssertTrue(dash.writes(of: .mysteryBox).isEmpty, "Nothing is written while the bike owns the screen")
        XCTAssertTrue(updates.all.contains { $0.bikeOwnsScreen })

        // Presses are refused until the grant.
        engine.press(.next)
        await engine.settle()
        XCTAssertTrue(engine.mirrorState.bikeOwnsScreen)

        // The grant: the carousel goes out, from the start.
        handlebar(session, 0x09)
        await eventually { dash.writes(of: .mysteryBox).count >= 1 }
        await engine.settle()
        await eventually { engine.mirrorState.projection?.delivery == .confirmed }
        XCTAssertEqual("Weather", header(dash.writes(of: .mysteryBox).last!))
        XCTAssertEqual(0x01, bodyType(dash.writes(of: .mysteryBox).last!))

        // NEXT moves to Music, SELECT opens the live music page.
        handlebar(session, 0x02)
        await eventually { self.page(engine)?.title == "Music" && self.page(engine)?.kind == .menu }
        handlebar(session, 0x04)
        await eventually { self.page(engine)?.pageName == "MusicPage" }
        await eventually { dash.writes(of: .mysteryBox).last.map { self.bodyType($0) } == 0x02 }
        XCTAssertTrue(contains(dash.writes(of: .mysteryBox).last!, "Starboy"))
        XCTAssertEqual(.play, page(engine)?.action(at: .primary)?.token)

        // BACK toggles playback through the player; the player's change repaints the page.
        let writtenBeforeToggle = dash.writes(of: .mysteryBox).count
        handlebar(session, 0x03)
        await eventually { music.calls.value == ["toggle"] }
        await eventually { self.page(engine)?.action(at: .primary)?.token == .pause }
        await eventually { dash.writes(of: .mysteryBox).count == writtenBeforeToggle + 1 }
        let paused = [UInt8](dash.writes(of: .mysteryBox).last!)
        XCTAssertTrue(paused.contains(UInt8(IconId.livePause.id)))

        // MENU goes back to the carousel, where the cursor was left.
        handlebar(session, 0x08)
        await eventually { self.page(engine)?.pageName == "RootMenu" }
        XCTAssertEqual("Music", page(engine)?.title)

        // PREVIOUS to Weather, SELECT opens it with the reading.
        handlebar(session, 0x01)
        await eventually { self.page(engine)?.title == "Weather" && self.page(engine)?.kind == .menu }
        handlebar(session, 0x04)
        await eventually { self.page(engine)?.pageName == "WeatherPage" }
        await eventually { dash.writes(of: .mysteryBox).last.map { self.contains($0, "Vigo") } == true }
        let weatherFrame = dash.writes(of: .mysteryBox).last!
        XCTAssertTrue(contains(weatherFrame, "21°C Partly cloudy"))
        XCTAssertEqual(["21°C Partly cloudy", "Vigo"], page(engine)?.lines)
        XCTAssertEqual(
            [.locality("Vigo"), .current(condition: .sunAndCloud, temperature: 21)],
            engine.forecast()
        )

        // BACK leaves the weather page.
        handlebar(session, 0x03)
        await eventually { self.page(engine)?.pageName == "RootMenu" }
        await eventually { dash.writes(of: .mysteryBox).last.map { self.bodyType($0) } == 0x01 }

        // The bike takes the screen back: the mirror says so, and the page waits.
        handlebar(session, 0x0A)
        await eventually { engine.mirrorState.bikeOwnsScreen }
        engine.requestHandover()
        await engine.settle()
        XCTAssertEqual(.clusterOwnsScreen(handoverPending: true, grantOverdue: false), engine.mirrorState)
        XCTAssertEqual(Data([0x0A, UInt8(dash.writes(of: .requestSabMode).last![1])]), dash.writes(of: .requestSabMode).last)
        handlebar(session, 0x09)
        await eventually { self.page(engine)?.pageName == "RootMenu" }

        // Detach: back to preview, from the carousel, and nothing more is written.
        engine.detach()
        await engine.settle()
        XCTAssertTrue(engine.mirrorState.isPreview)
        XCTAssertEqual("RootMenu", page(engine)?.pageName)
        XCTAssertNil(engine.attachedSession)
        let written = dash.writes.count
        handlebar(session, 0x04)
        engine.press(.select)
        await engine.settle()
        XCTAssertEqual("WeatherPage", page(engine)?.pageName)
        XCTAssertEqual(written, dash.writes.count)
        session.stop()
    }

    func testAnAssumedGrantIsFollowedOnTick() async {
        let dash = FakeDash()
        let engine = DashEngine(musicControl: nil, weather: nil, clock: clock)
        let session = makeSession(dash)
        await session.start()
        engine.attach(session: session)
        await engine.settle()
        XCTAssertTrue(engine.mirrorState.bikeOwnsScreen)

        // The rider tells the session to write without the dash's word.
        XCTAssertTrue(session.input.assumeSabMode())
        engine.tick()
        await engine.settle()

        await eventually { engine.mirrorState.projection?.delivery == .handoverUnconfirmed }
        XCTAssertEqual("RootMenu", page(engine)?.pageName)
        session.stop()
    }

    func testAHandoverRequestIsMirroredAsPending() async {
        let dash = FakeDash()
        let engine = DashEngine(musicControl: nil, weather: nil, clock: clock)
        let session = makeSession(dash)
        engine.attach(session: session)
        await engine.settle()

        session.receive(functionNotification: Data([0x0A]))
        await engine.settle()
        XCTAssertTrue(engine.mirrorState.bikeOwnsScreen)
        engine.requestHandover()
        await engine.settle()
        XCTAssertEqual(.clusterOwnsScreen(handoverPending: true, grantOverdue: false), engine.mirrorState)
        session.stop()
    }

    func testAPopUpInPreviewLivesInTheMirrorAndDismissesOnSelect() async {
        let engine = DashEngine(musicControl: nil, weather: nil, clock: clock)
        engine.post(QueuedPopUp(id: "hi", message: "Hello", icon: .incomingMessage))
        await engine.settle()
        XCTAssertEqual("hi", engine.mirrorState.projection?.popUp?.id)

        engine.press(.select)
        await engine.settle()
        XCTAssertNil(engine.mirrorState.projection?.popUp)
        XCTAssertEqual("RootMenu", page(engine)?.pageName, "The press dismissed the popup and opened nothing")
    }

    func testInvalidateRepaintsTheMirrorWithFreshData() async {
        let weather = FakeWeather()
        let engine = DashEngine(musicControl: nil, weather: weather, clock: clock)
        await engine.settle()
        XCTAssertEqual([], page(engine)?.lines)

        weather.currentWeather = viGo
        engine.invalidate()
        await engine.settle()
        XCTAssertEqual(["21°C"], page(engine)?.lines)
    }
}
