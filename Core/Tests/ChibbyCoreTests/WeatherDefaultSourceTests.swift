// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class WeatherDefaultSourceTests: XCTestCase {

    // MARK: Fakes

    private final class FakeLocationSource: LocationSource, @unchecked Sendable {
        let position: Locked<GeoPosition?>
        let calls = Locked(0)

        init(_ position: GeoPosition?) { self.position = Locked(position) }

        func currentPosition() async -> GeoPosition? {
            calls.mutate { $0 += 1 }
            return position.value
        }
    }

    private struct NoRoute: Error {}

    private final class FakeHttpGetClient: HttpGetClient, @unchecked Sendable {
        let urls = Locked<[String]>([])
        let respond = Locked<@Sendable (String) throws -> String>({ _ in bodyFor(temperature: "21.6", code: "2") })
        let hangs = Locked(false)
        let delay = Locked<(clock: ManualClock, duration: Duration)?>(nil)

        func get(_ url: String) async throws -> String {
            urls.mutate { $0.append(url) }
            if hangs.value {
                try await Task.sleep(for: .seconds(1_000_000))
            }
            if let delay = delay.value {
                try await delay.clock.sleep(for: delay.duration)
            }
            return try respond.value(url)
        }
    }

    private final class FakeWeatherCache: WeatherCache, @unchecked Sendable {
        let stored = Locked<WeatherInfo?>(nil)
        let loaded = Locked<WeatherInfo?>(nil)
        let storedPosition = Locked<GeoPosition?>(nil)
        let saves = Locked(0)

        func load() async -> WeatherInfo? { loaded.value }
        func lastPosition() async -> GeoPosition? { storedPosition.value }
        func save(_ info: WeatherInfo) async {
            stored.value = info
            saves.mutate { $0 += 1 }
        }
    }

    private let madrid = GeoPosition(latitude: 40.42, longitude: -3.70, locality: "Madrid")

    private func madrid(latitude: Double) -> GeoPosition {
        GeoPosition(latitude: latitude, longitude: -3.70, locality: "Madrid")
    }

    /// One scenario: a manual clock, and a wall clock that starts at the epoch and moves with it.
    private struct World {
        let clock = ManualClock()
        let location: FakeLocationSource
        let http = FakeHttpGetClient()
        let cache = FakeWeatherCache()

        init(position: GeoPosition?) {
            location = FakeLocationSource(position)
        }

        func source(
            unit: TemperatureUnit = .celsius,
            refreshInterval: @escaping @Sendable () async -> Duration = { .seconds(15 * 60) }
        ) -> DefaultWeatherSource {
            let clock = clock
            let start = clock.now
            return DefaultWeatherSource(
                locationSource: location,
                httpClient: http,
                cache: cache,
                temperatureUnit: unit,
                now: {
                    let elapsed = (clock.now - start).components
                    return Date(timeIntervalSince1970: Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18)
                },
                clock: clock,
                refreshInterval: refreshInterval
            )
        }

        func advance(minutes: Int) async { await clock.advance(by: .seconds(minutes * 60)) }
        func advance(seconds: Int) async { await clock.advance(by: .seconds(seconds)) }
    }

    private func started(_ world: World, _ source: DefaultWeatherSource) async {
        await source.start()
        await ManualClock.settle()
    }

    // MARK: Tests

    func testPublishesTheCachedReadingBeforeTheFirstFetch() async {
        let world = World(position: nil)
        world.cache.loaded.value = WeatherInfo(
            locationName: "Barcelona",
            temperature: 24,
            caption: .clear,
            type: .sunny,
            timestamp: 1
        )
        // No fix, so nothing can overwrite the cached reading: this test is about the cache alone.
        let weather = world.source()

        await started(world, weather)

        let published = await weather.currentWeather
        XCTAssertEqual(published?.locationName, "Barcelona")
        XCTAssertTrue(world.http.urls.value.isEmpty)
    }

    func testPublishesNothingWhenTheCacheIsEmptyAndThereIsNoFix() async {
        let world = World(position: nil)
        let weather = world.source()

        await started(world, weather)

        let published = await weather.currentWeather
        XCTAssertNil(published)
    }

    /// An immediate tick, then every fifteen minutes: the source only lives while a session does,
    /// and an hourly period would be one reading per ride.
    func testFetchesImmediatelyOnStartAndThenEveryFifteenMinutes() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)
        XCTAssertEqual(world.http.urls.value.count, 1)

        world.location.position.value = madrid(latitude: 40.48)
        await world.advance(minutes: 15)
        XCTAssertEqual(world.http.urls.value.count, 2)

        world.location.position.value = madrid(latitude: 40.54)
        await world.advance(minutes: 15)
        XCTAssertEqual(world.http.urls.value.count, 3)

        world.location.position.value = madrid(latitude: 40.60)
        await world.advance(minutes: 15)
        XCTAssertEqual(world.http.urls.value.count, 4)
    }

    func testTicksAtTheIntervalTheRiderChose() async {
        let world = World(position: madrid)
        let weather = world.source(refreshInterval: { .seconds(30 * 60) })

        await started(world, weather)
        XCTAssertEqual(world.http.urls.value.count, 1)

        world.location.position.value = madrid(latitude: 40.48)
        await world.advance(minutes: 29)
        XCTAssertEqual(world.http.urls.value.count, 1, "No tick before the chosen interval")

        await world.advance(minutes: 1)
        XCTAssertEqual(world.http.urls.value.count, 2)
    }

    /// Read once per session, at start: a change with the session live applies to the next one.
    func testReadsTheRefreshIntervalOncePerSession() async {
        let world = World(position: madrid)
        let reads = Locked(0)
        let chosen = Locked(Duration.seconds(15 * 60))
        let weather = world.source(refreshInterval: {
            reads.mutate { $0 += 1 }
            return chosen.value
        })

        await started(world, weather)
        chosen.value = .seconds(5 * 60)
        world.location.position.value = madrid(latitude: 40.48)
        await world.advance(minutes: 14)
        XCTAssertEqual(world.http.urls.value.count, 1, "The live session keeps the interval it started with")
        await world.advance(minutes: 1)
        XCTAssertEqual(world.http.urls.value.count, 2)
        XCTAssertEqual(reads.value, 1)

        await weather.stop()
        await started(world, weather)
        XCTAssertEqual(reads.value, 2, "The next session reads it again")
        await weather.stop()
    }

    /// A session that starts with no fix must not wait the full fifteen minutes before asking again
    /// and leave the weather slot blank: a failed attempt retries a minute later.
    func testRetriesAMinuteAfterStartingWithoutAFix() async {
        let world = World(position: nil)
        let weather = world.source()

        await started(world, weather)
        XCTAssertTrue(world.http.urls.value.isEmpty)

        world.location.position.value = madrid
        await world.advance(minutes: 1)

        XCTAssertEqual(world.http.urls.value.count, 1)
        let published = await weather.currentWeather
        XCTAssertEqual(published?.locationName, "Madrid")
        await weather.stop()
    }

    func testRetriesAMinuteAfterAFailedRequest() async {
        let world = World(position: madrid)
        world.http.respond.value = { _ in throw NoRoute() }
        let weather = world.source()

        await started(world, weather)
        XCTAssertEqual(world.http.urls.value.count, 1)

        world.http.respond.value = { _ in bodyFor(temperature: "21.6", code: "2") }
        await world.advance(minutes: 1)

        XCTAssertEqual(world.http.urls.value.count, 2)
        let published = await weather.currentWeather
        XCTAssertEqual(published?.temperature, 22)
        await weather.stop()
    }

    /// Stopping under a request that is in flight is not a failed request: nothing is published,
    /// nothing is retried, and the request is cancelled.
    func testStoppingMidRequestIsNotAFailedRequest() async {
        let world = World(position: madrid)
        world.http.hangs.value = true
        let weather = world.source()

        await started(world, weather)
        XCTAssertEqual(world.http.urls.value.count, 1)

        await weather.stop()
        world.http.hangs.value = false
        await world.advance(minutes: 5)

        XCTAssertEqual(world.http.urls.value.count, 1)
        let published = await weather.currentWeather
        XCTAssertNil(published)
        XCTAssertEqual(world.cache.saves.value, 0)
    }

    func testARequestThatTimesOutStillReadsAsFailed() async {
        let world = World(position: madrid)
        world.http.hangs.value = true
        let weather = world.source()

        await started(world, weather)
        await world.advance(seconds: 10)
        world.http.hangs.value = false
        await world.advance(minutes: 1)

        XCTAssertEqual(world.http.urls.value.count, 2)
        let published = await weather.currentWeather
        XCTAssertEqual(published?.temperature, 22)
        await weather.stop()
    }

    /// After a good reading the cadence is the normal one: no retry a minute later.
    func testDoesNotRetryEarlyAfterAGoodReading() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)
        world.location.position.value = madrid(latitude: 40.60)
        await world.advance(minutes: 14)

        XCTAssertEqual(world.http.urls.value.count, 1)
        await weather.stop()
    }

    /// With no fix the stored position of the last good reading is still a place: the rider usually
    /// sets off near where the last ride ended, and a reading for there beats a blank page. It is
    /// used even when the reading itself is past the cache's TTL.
    func testFetchesForTheStoredPositionWhenThereIsNoFix() async {
        let world = World(position: nil)
        world.cache.storedPosition.value = madrid
        let weather = world.source()

        await started(world, weather)

        XCTAssertEqual(world.http.urls.value.count, 1)
        XCTAssertTrue(world.http.urls.value.first?.contains("latitude=40.42") == true)
        let published = await weather.currentWeather
        XCTAssertEqual(published?.locationName, "Madrid")
        await weather.stop()
    }

    /// The stored position is a stand-in: the source keeps looking for a real fix every minute.
    func testKeepsLookingForARealFixAfterUsingTheStoredPosition() async {
        let world = World(position: nil)
        world.cache.storedPosition.value = madrid
        let weather = world.source()

        await started(world, weather)
        XCTAssertEqual(world.http.urls.value.count, 1)

        world.location.position.value = GeoPosition(latitude: 42.24, longitude: -8.72, locality: "Vigo")
        await world.advance(minutes: 1)

        XCTAssertEqual(world.http.urls.value.count, 2)
        let published = await weather.currentWeather
        XCTAssertEqual(published?.locationName, "Vigo")
        await weather.stop()
    }

    /// And while there is still no fix, the minute retries do not hit the network again.
    func testDoesNotRefetchTheStoredPositionEveryMinute() async {
        let world = World(position: nil)
        world.cache.storedPosition.value = madrid
        let weather = world.source()

        await started(world, weather)
        await world.advance(minutes: 10)

        XCTAssertEqual(world.http.urls.value.count, 1)
        await weather.stop()
    }

    func testSavesThePositionAlongsideTheReading() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)

        XCTAssertEqual(world.cache.stored.value?.latitude, 40.42)
        XCTAssertEqual(world.cache.stored.value?.longitude, -3.70)
        await weather.stop()
    }

    func testPeriodicTickSkipsHttpFetchWhenDisplacementUnderFiveKmAndElapsedUnderFortyFiveMinutes() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)
        XCTAssertEqual(world.http.urls.value.count, 1)

        // Small displacement (< 5 km) and elapsed 15 min (< 45 min) -> skips HTTP fetch
        world.location.position.value = madrid(latitude: 40.43)
        await world.advance(minutes: 15)
        XCTAssertEqual(world.http.urls.value.count, 1)

        // Elapsed 30 minutes, still under 5 km -> skips HTTP fetch
        await world.advance(minutes: 15)
        XCTAssertEqual(world.http.urls.value.count, 1)
        await weather.stop()
    }

    func testPeriodicTickQueriesHttpFetchWhenDisplacementReachesFiveKilometers() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)
        XCTAssertEqual(world.http.urls.value.count, 1)

        // Move >= 5 km (from 40.42 to 40.48 is ~6.6 km) -> queries HTTP fetch
        world.location.position.value = madrid(latitude: 40.48)
        await world.advance(minutes: 15)
        XCTAssertEqual(world.http.urls.value.count, 2)
        await weather.stop()
    }

    func testPeriodicTickQueriesHttpFetchWhenStationaryAfterFortyFiveMinutes() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)
        XCTAssertEqual(world.http.urls.value.count, 1)

        await world.advance(minutes: 15)
        XCTAssertEqual(world.http.urls.value.count, 1)

        await world.advance(minutes: 15)
        XCTAssertEqual(world.http.urls.value.count, 1)

        // At 45 minutes stationary, elapsed reaches max interval -> queries HTTP
        await world.advance(minutes: 15)
        XCTAssertEqual(world.http.urls.value.count, 2)
        await weather.stop()
    }

    func testManualRefreshBypassesDisplacementAndTimeThresholds() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)
        XCTAssertEqual(world.http.urls.value.count, 1)

        // Stationary (< 5 km) and elapsed 61 seconds (< 45 min): manual refresh forces fetch
        world.clock.skip(by: .seconds(61))
        await weather.refresh()
        XCTAssertEqual(world.http.urls.value.count, 2)
        await weather.stop()
    }

    func testPublishesAFetchedReadingWithTheLocalityOfTheFix() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)

        let published = await weather.currentWeather
        XCTAssertEqual(
            published,
            WeatherInfo(
                locationName: "Madrid",
                temperature: 22,
                temperatureUnit: "°C",
                caption: .partlyCloudy,
                type: .sunAndCloud,
                timestamp: 0,
                latitude: 40.42,
                longitude: -3.70
            )
        )
        await weather.stop()
    }

    /// The page that only speaks needs the hours ahead, because the reading itself is exactly what
    /// is already shown without entering.
    func testAFetchPublishesTheHourlySegmentsAlongsideTheCurrentReading() async {
        let world = World(position: madrid)
        world.http.respond.value = { _ in bodyWithHourly() }
        let weather = world.source()

        await started(world, weather)

        let published = await weather.currentWeather
        XCTAssertEqual(published?.temperature, 22)
        let expectedTimestamps: [Int64] = [3 * 3_600_000, 6 * 3_600_000, 9 * 3_600_000]
        XCTAssertEqual(published?.hourly.map(\.timestamp), expectedTimestamps)
        XCTAssertEqual(published?.hourly[1].caption, .rain)
        XCTAssertEqual(published?.hourly[1].type, .rain)
        // What is published is what is stored: a restart must not lose the hours ahead.
        XCTAssertEqual(published, world.cache.stored.value)
        await weather.stop()
    }

    /// A response with no `hourly` block, which is also what a slow or partial answer looks like. A
    /// reading with no hours ahead is still a reading.
    func testAResponseWithNoHourlyBlockStillPublishesTheCurrentReading() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)

        let published = await weather.currentWeather
        XCTAssertEqual(published?.temperature, 22)
        XCTAssertEqual(published?.hourly.isEmpty, true)
        await weather.stop()
    }

    func testLeavesTheLocationNameEmptyWhenReverseGeocodingFoundNothing() async {
        let world = World(position: GeoPosition(latitude: 40.42, longitude: -3.70, locality: nil))
        let weather = world.source()

        await started(world, weather)

        let published = await weather.currentWeather
        XCTAssertEqual(published?.locationName, "")
        await weather.stop()
    }

    func testManualRefreshForcesAFetch() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)
        world.clock.skip(by: .seconds(61))

        await weather.refresh()

        XCTAssertEqual(world.http.urls.value.count, 2)
        await weather.stop()
    }

    /// A refresh can come from a handlebar switch that bounces, and the sky does not move in a minute.
    func testManualRefreshInsideTheDebounceWindowDoesNotTouchTheNetwork() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)
        world.clock.skip(by: .seconds(30))

        await weather.refresh()
        await weather.refresh()

        XCTAssertEqual(world.http.urls.value.count, 1)
        await weather.stop()
    }

    func testRefreshBeforeStartIsANoOp() async {
        let world = World(position: madrid)
        let weather = world.source()

        await weather.refresh()

        XCTAssertEqual(world.location.calls.value, 0)
        XCTAssertTrue(world.http.urls.value.isEmpty)
    }

    /// "I could not update" and "I know nothing" are different states: publishing nil over a good
    /// reading would blink the page to standby mid-ride.
    func testKeepsTheLastGoodReadingWhenTheNetworkFails() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)
        let good = await weather.currentWeather

        world.http.respond.value = { _ in throw NoRoute() }
        world.location.position.value = madrid(latitude: 40.48)
        await world.advance(minutes: 15)

        let after = await weather.currentWeather
        XCTAssertEqual(after, good)
        XCTAssertNotNil(after)
        await weather.stop()
    }

    func testKeepsTheLastGoodReadingWhenTheResponseIsUnparseable() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)
        let good = await weather.currentWeather

        world.http.respond.value = { _ in "<html>502 Bad Gateway</html>" }
        world.location.position.value = madrid(latitude: 40.48)
        await world.advance(minutes: 15)

        let after = await weather.currentWeather
        XCTAssertEqual(after, good)
        XCTAssertNotNil(after)
        await weather.stop()
    }

    func testKeepsTheLastGoodReadingWhenTheFixDisappears() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)
        let good = await weather.currentWeather

        world.location.position.value = nil
        await world.advance(minutes: 15)

        let after = await weather.currentWeather
        XCTAssertEqual(after, good)
        XCTAssertEqual(world.http.urls.value.count, 1)
        await weather.stop()
    }

    func testWritesTheCacheOnlyAfterAGoodFetch() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)
        XCTAssertEqual(world.cache.saves.value, 1)
        let published = await weather.currentWeather
        XCTAssertEqual(published, world.cache.stored.value)

        world.http.respond.value = { _ in throw NoRoute() }
        world.location.position.value = madrid(latitude: 40.48)
        await world.advance(minutes: 15)

        XCTAssertEqual(world.cache.saves.value, 1)
        await weather.stop()
    }

    func testAUnitChangeForcesAFetchButTheInitialUnitDoesNot() async {
        let world = World(position: madrid)
        let weather = world.source(unit: .celsius)

        await started(world, weather)
        XCTAssertEqual(world.http.urls.value.count, 1)
        XCTAssertTrue(world.http.urls.value.first?.hasSuffix("temperature_unit=celsius") == true)

        await weather.setTemperatureUnit(.celsius)
        XCTAssertEqual(world.http.urls.value.count, 1, "The unit it already has is not a change")

        await weather.setTemperatureUnit(.fahrenheit)

        XCTAssertEqual(world.http.urls.value.count, 2)
        XCTAssertTrue(world.http.urls.value.last?.hasSuffix("temperature_unit=fahrenheit") == true)
        await weather.stop()
    }

    func testAUnitChangeBeforeStartOnlyChangesTheNextRequest() async {
        let world = World(position: madrid)
        let weather = world.source(unit: .celsius)

        await weather.setTemperatureUnit(.fahrenheit)
        XCTAssertTrue(world.http.urls.value.isEmpty)

        await started(world, weather)

        XCTAssertTrue(world.http.urls.value.first?.hasSuffix("temperature_unit=fahrenheit") == true)
        await weather.stop()
    }

    /// A request that never answers must not wedge the periodic loop.
    func testGivesUpOnARequestThatNeverAnswers() async {
        let world = World(position: madrid)
        world.http.delay.value = (world.clock, .seconds(60))
        let weather = world.source()

        await started(world, weather)
        let first = await weather.currentWeather
        XCTAssertNil(first)

        // The request gives up ten seconds in, and a failed attempt retries a minute after that.
        await world.advance(seconds: 69)
        XCTAssertEqual(world.http.urls.value.count, 1)
        await world.advance(seconds: 1)
        XCTAssertEqual(world.http.urls.value.count, 2)
        await weather.stop()
    }

    func testSurvivesASecondSessionAfterStop() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)
        XCTAssertEqual(world.http.urls.value.count, 1)

        // Session 1 ends and the source is stopped.
        await weather.stop()

        // Session 2 starts on the same source.
        await started(world, weather)

        // Past the debounce, a refresh on session 2 reaches the network.
        world.clock.skip(by: .seconds(61))
        await weather.refresh()

        XCTAssertEqual(world.http.urls.value.count, 2, "session 2 must be able to refresh")
        await weather.stop()
    }

    func testStopCancelsThePeriodicLoop() async {
        let world = World(position: madrid)
        let weather = world.source()

        await started(world, weather)
        XCTAssertEqual(world.http.urls.value.count, 1)

        await weather.stop()

        // Location changes significantly (> 5 km) and 16 minutes pass.
        world.location.position.value = GeoPosition(latitude: 41.0, longitude: -3.70, locality: "Segovia")
        await world.advance(minutes: 16)

        XCTAssertEqual(world.http.urls.value.count, 1, "stopping the weather source must cancel the periodic loop")
    }

    // MARK: The explicit tick

    /// A host that runs only briefly drives the policy itself: no session is needed, the stored
    /// reading is restored, and the fetch rules are the periodic ones.
    func testRefreshIfStaleWorksWithoutASession() async {
        let world = World(position: madrid)
        world.cache.loaded.value = WeatherInfo(locationName: "Barcelona", temperature: 24, timestamp: 1)
        let weather = world.source()

        let settled = await weather.refreshIfStale()

        XCTAssertTrue(settled)
        XCTAssertEqual(world.http.urls.value.count, 1)
        let published = await weather.currentWeather
        XCTAssertEqual(published?.locationName, "Madrid")
    }

    func testRefreshIfStaleRestoresTheStoredReadingEvenWithoutAFix() async {
        let world = World(position: nil)
        world.cache.loaded.value = WeatherInfo(locationName: "Barcelona", temperature: 24, timestamp: 1)
        let weather = world.source()

        let settled = await weather.refreshIfStale()

        XCTAssertFalse(settled, "no fix and no stored position is a failed attempt")
        let published = await weather.currentWeather
        XCTAssertEqual(published?.locationName, "Barcelona")
        XCTAssertTrue(world.http.urls.value.isEmpty)
    }

    func testRefreshIfStaleFollowsTheDisplacementAndStalenessRules() async {
        let world = World(position: madrid)
        let weather = world.source()

        _ = await weather.refreshIfStale()
        XCTAssertEqual(world.http.urls.value.count, 1)

        // Inside the debounce window: the same request twice is one request.
        _ = await weather.refreshIfStale()
        XCTAssertEqual(world.http.urls.value.count, 1)

        // Stationary and recent: nothing to fetch.
        world.clock.skip(by: .seconds(20 * 60))
        let skipped = await weather.refreshIfStale()
        XCTAssertTrue(skipped)
        XCTAssertEqual(world.http.urls.value.count, 1)

        // Moved 5 km or more: fetch.
        world.location.position.value = madrid(latitude: 40.48)
        _ = await weather.refreshIfStale()
        XCTAssertEqual(world.http.urls.value.count, 2)

        // Stationary for 45 minutes: fetch.
        world.clock.skip(by: .seconds(45 * 60))
        _ = await weather.refreshIfStale()
        XCTAssertEqual(world.http.urls.value.count, 3)
    }

    func testRefreshIfStaleReportsAFailedRequest() async {
        let world = World(position: madrid)
        world.http.respond.value = { _ in throw NoRoute() }
        let weather = world.source()

        let settled = await weather.refreshIfStale()

        XCTAssertFalse(settled)
        let published = await weather.currentWeather
        XCTAssertNil(published)
    }

    // MARK: Updates

    func testUpdatesStartWithTheCurrentReadingThenFollowEveryChange() async {
        let world = World(position: madrid)
        let weather = world.source()
        let stream = await weather.updates()
        var iterator = stream.makeAsyncIterator()

        let initial = await iterator.next()
        XCTAssertEqual(initial, .some(nil))

        _ = await weather.refreshIfStale()
        let next = await iterator.next()
        XCTAssertEqual(next??.temperature, 22)
    }

    func testEqualReadingsAreNotPublishedTwice() async {
        let world = World(position: madrid)
        world.cache.loaded.value = nil
        let weather = world.source()
        let stream = await weather.updates()
        let seen = Locked<[WeatherInfo?]>([])
        let collector = Task {
            for await value in stream { seen.mutate { $0.append(value) } }
        }

        _ = await weather.refreshIfStale()
        world.clock.skip(by: .seconds(61))
        await weather.refresh() // not started: ignored
        await ManualClock.settle()
        collector.cancel()

        XCTAssertEqual(seen.value.count, 2)
        XCTAssertNil(seen.value.first ?? nil)
    }
}

private func bodyFor(temperature: String, code: String) -> String {
    """
    {
      "current_units": { "temperature_2m": "°C" },
      "current": { "temperature_2m": \(temperature), "weather_code": \(code) }
    }
    """
}

/// The shape `forecast_days=2&timeformat=unixtime` answers: a slot per hour from midnight, as three
/// arrays walked index by index. The test clock starts at zero, so slot `n` is `n` hours in.
private func bodyWithHourly() -> String {
    let times = (0..<24).map { String($0 * 3600) }.joined(separator: ", ")
    let temperatures = (0..<24).map { "\(10 + $0).0" }.joined(separator: ", ")
    // Every slot rains except the very first, so a picked slot cannot be confused with slot zero.
    let codes = (0..<24).map { $0 == 0 ? "0" : "61" }.joined(separator: ", ")
    return """
        {
          "current_units": { "temperature_2m": "°C" },
          "current": { "temperature_2m": 21.6, "weather_code": 2 },
          "hourly": {
            "time": [\(times)],
            "temperature_2m": [\(temperatures)],
            "weather_code": [\(codes)]
          }
        }
        """
}
