// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The single owner of the forecast: the refresh cadence, the published reading and the cache
/// write all live here, and nothing else may move any of them.
///
/// Everything platform-shaped is behind a port (``LocationSource``, ``HttpGetClient``,
/// ``WeatherCache``), so the whole policy (cadence, debounce, what a failure does) is testable.
///
/// Two rules are worth stating because they are not obvious from the code:
///
/// 1. **A failure never publishes `nil` over a good reading.** "I could not update" and "I know
///    nothing" are different states, and confusing them blinks the page to standby mid-ride.
/// 2. **The debounce is on the last attempt, not the last success.** A manual refresh right behind
///    an automatic one is the same request twice.
///
/// A host that is suspended most of the time, and runs only briefly after an event, drives the
/// policy with ``refreshIfStale()`` instead of (or as well as) ``start()``: each call is one tick,
/// and it fetches only when the position moved by 5 km or more, or the last good fetch is 45
/// minutes old, or there is no good fetch yet.
public actor DefaultWeatherSource: WeatherSource {

    private let locationSource: LocationSource
    private let httpClient: HttpGetClient
    private let cache: WeatherCache
    private let now: @Sendable () -> Date
    private let clock: SessionClock
    private let refreshInterval: @Sendable () async -> Duration
    private let failureRetryInterval: Duration
    private let manualRefreshDebounce: Duration
    private let requestTimeout: Duration

    private var unit: TemperatureUnit
    private var published: WeatherInfo?
    private var observers: [UUID: AsyncStream<WeatherInfo?>.Continuation] = [:]

    private var loop: Task<Void, Never>?
    private var restoredOnce = false

    private var fetching = false
    private var fetchWaiters: [CheckedContinuation<Void, Never>] = []
    private var lastAttemptAtMillis: Int64?
    private var lastWeatherPosition: GeoPosition?
    private var lastSuccessfulFetchAtMillis: Int64?

    /// Moving less than this since the last good reading, within ``maxStationaryInterval``, makes
    /// a periodic tick skip the network.
    public static let displacementThresholdKm = 5.0

    /// The longest a reading is allowed to stand while the rider stays put: 45 minutes.
    public static let maxStationaryInterval: Duration = .seconds(45 * 60)

    /// - Parameters:
    ///   - temperatureUnit: the scale to request; change it later with ``setTemperatureUnit(_:)``.
    ///   - now: the wall clock, for the reading's timestamp and for the forecast slots.
    ///   - clock: the monotonic clock, for the periodic sleeps and the request timeout.
    ///   - refreshInterval: the cadence of the periodic tick. Read once per ``start()``: a change
    ///     with the session live applies to the next one.
    ///   - failureRetryInterval: how soon a failed attempt is tried again by the periodic loop.
    ///   - manualRefreshDebounce: attempts closer together than this are one request.
    ///   - requestTimeout: how long one request may take before it reads as failed.
    public init(
        locationSource: LocationSource,
        httpClient: HttpGetClient,
        cache: WeatherCache,
        temperatureUnit: TemperatureUnit,
        now: @escaping @Sendable () -> Date = { Date() },
        clock: SessionClock = SystemClock(),
        refreshInterval: @escaping @Sendable () async -> Duration = { .seconds(15 * 60) },
        failureRetryInterval: Duration = .seconds(60),
        manualRefreshDebounce: Duration = .seconds(60),
        requestTimeout: Duration = .seconds(10)
    ) {
        self.locationSource = locationSource
        self.httpClient = httpClient
        self.cache = cache
        self.unit = temperatureUnit
        self.now = now
        self.clock = clock
        self.refreshInterval = refreshInterval
        self.failureRetryInterval = failureRetryInterval
        self.manualRefreshDebounce = manualRefreshDebounce
        self.requestTimeout = requestTimeout
    }

    // MARK: WeatherSource

    public var currentWeather: WeatherInfo? { published }

    public func updates() -> AsyncStream<WeatherInfo?> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(
            of: WeatherInfo?.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        observers[id] = continuation
        continuation.yield(published)
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeObserver(id) }
        }
        return stream
    }

    public func start() {
        guard loop == nil else { return }
        loop = Task { [self] in await runSession() }
    }

    public func stop() {
        loop?.cancel()
        loop = nil
    }

    public func refresh() async {
        guard loop != nil else { return }
        _ = await fetch(force: true, bypassDebounce: false)
    }

    @discardableResult
    public func refreshIfStale() async -> Bool {
        await restoreCachedReadingIfNeeded()
        return await fetch(force: false, bypassDebounce: false)
    }

    // MARK: Unit

    /// Changes the scale requested from now on. With a session running, a real change refetches at
    /// once, past the debounce; setting the scale it already has does nothing.
    public func setTemperatureUnit(_ newUnit: TemperatureUnit) async {
        guard newUnit != unit else { return }
        unit = newUnit
        guard loop != nil else { return }
        _ = await fetch(force: true, bypassDebounce: true)
    }

    // MARK: Session

    private func runSession() async {
        let tick = await refreshInterval()

        // The stored reading opens the page on the first frame, before the network has had a
        // chance to answer.
        if let cached = await cache.load() {
            publish(cached)
        }
        restoredOnce = true

        // An immediate tick, then periodic. A failed attempt comes back after a minute instead: a
        // session that starts without a fix must not leave the page blank for a quarter of an
        // hour.
        while !Task.isCancelled {
            let settled = await fetch(force: false, bypassDebounce: false)
            if Task.isCancelled { return }
            do {
                try await clock.sleep(for: settled ? tick : failureRetryInterval)
            } catch {
                return
            }
        }
    }

    private func restoreCachedReadingIfNeeded() async {
        guard !restoredOnce, published == nil else { return }
        restoredOnce = true
        if let cached = await cache.load(), published == nil {
            publish(cached)
        }
    }

    private func publish(_ info: WeatherInfo) {
        guard published != info else { return }
        published = info
        for continuation in observers.values { continuation.yield(info) }
    }

    private func removeObserver(_ id: UUID) {
        observers[id] = nil
    }

    // MARK: Fetch

    private func millis(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
    }

    private func acquireFetchLock() async {
        if !fetching {
            fetching = true
            return
        }
        await withCheckedContinuation { fetchWaiters.append($0) }
    }

    private func releaseFetchLock() {
        if fetchWaiters.isEmpty {
            fetching = false
        } else {
            fetchWaiters.removeFirst().resume()
        }
    }

    /// Returns `false` when the attempt failed (no fix, no answer, or an unusable one), which is
    /// what brings the periodic loop back early. A skipped attempt (debounced, or not far enough)
    /// is settled: nothing went wrong.
    private func fetch(force: Bool, bypassDebounce: Bool) async -> Bool {
        await acquireFetchLock()
        defer { releaseFetchLock() }
        if Task.isCancelled { return false }

        let nowMillis = millis(now())
        let debounceMillis = Int64(manualRefreshDebounce.components.seconds) * 1000
            + Int64(manualRefreshDebounce.components.attoseconds / 1_000_000_000_000_000)
        if !bypassDebounce, let last = lastAttemptAtMillis, nowMillis - last < debounceMillis {
            return true
        }

        // Without a fix, the place of the last good reading stands in, and the attempt still
        // reads as failed so the loop keeps looking for a real fix every minute.
        let fix = await locationSource.currentPosition()
        var position = fix
        if position == nil {
            position = lastWeatherPosition
            if position == nil { position = await cache.lastPosition() }
        }
        guard let position else { return false }

        if !force, let lastPosition = lastWeatherPosition, let lastFetch = lastSuccessfulFetchAtMillis {
            let distanceKm = WeatherGeo.haversineMeters(
                lastPosition.latitude, lastPosition.longitude,
                position.latitude, position.longitude
            ) / 1_000.0
            let maxStationaryMillis: Int64 = 45 * 60 * 1000
            if distanceKm < Self.displacementThresholdKm && nowMillis - lastFetch < maxStationaryMillis {
                return fix != nil
            }
        }

        lastAttemptAtMillis = nowMillis

        let url = OpenMeteoUrlBuilder.currentWeather(
            latitude: position.latitude,
            longitude: position.longitude,
            unit: unit
        )
        let body: String
        do {
            body = try await getWithTimeout(url)
        } catch {
            // Only the session stopping under the request ends it silently; a timeout or a
            // transport error is a failed attempt.
            return false
        }

        guard let observation = OpenMeteoResponseParser.parse(body) else { return false }

        lastWeatherPosition = position
        lastSuccessfulFetchAtMillis = nowMillis

        // The hours ahead ride along in the same response, and a body that carries none is still a
        // reading: the page hangs on the reading, not on the forecast.
        let segments = selectForecastSegments(OpenMeteoResponseParser.parseHourly(body), nowMillis: nowMillis)

        let info = WeatherInfo(
            locationName: position.locality ?? "",
            temperature: observation.temperature,
            temperatureUnit: observation.unitSymbol,
            caption: observation.condition.caption,
            type: observation.condition.type,
            hourly: segments,
            timestamp: nowMillis,
            latitude: position.latitude,
            longitude: position.longitude
        )
        publish(info)
        await cache.save(info)
        return fix != nil
    }

    private struct RequestTimedOut: Error {}

    private func getWithTimeout(_ url: String) async throws -> String {
        let client = httpClient
        let clock = clock
        let timeout = requestTimeout
        return try await withThrowingTaskGroup(of: String?.self) { group in
            group.addTask { try await client.get(url) }
            group.addTask {
                try await clock.sleep(for: timeout)
                return nil
            }
            defer { group.cancelAll() }
            guard let first = try await group.next(), let body = first else { throw RequestTimedOut() }
            return body
        }
    }
}

/// Great-circle distance on a sphere, enough to tell whether the rider has moved.
enum WeatherGeo {

    static let earthRadiusMeters = 6_371_000.0

    static func haversineMeters(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let toRadians = 0.017453292519943295
        let dLat = (lat2 - lat1) * toRadians
        let dLon = (lon2 - lon1) * toRadians
        let h = sin(dLat / 2) * sin(dLat / 2) +
            cos(lat1 * toRadians) * cos(lat2 * toRadians) * sin(dLon / 2) * sin(dLon / 2)
        return earthRadiusMeters * 2 * atan2(h.squareRoot(), (1 - h).squareRoot())
    }
}
