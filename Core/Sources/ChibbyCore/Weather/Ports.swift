// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The one network call the weather makes.
///
/// A port, so the refresh policy can be tested without a network and the HTTP stack can be swapped
/// in one place.
public protocol HttpGetClient: Sendable {

    /// The body of a 2xx response. Throws on anything else.
    ///
    /// The call must honour task cancellation: the source races it against its request timeout and
    /// cancels it when the session stops.
    func get(_ url: String) async throws -> String
}

/// A fix good enough for weather: coarse coordinates plus a best-effort place name.
///
/// `locality` is `nil` whenever reverse geocoding is unavailable or finds nothing. It is
/// decoration, never a precondition.
public struct GeoPosition: Equatable, Hashable, Codable, Sendable {
    public let latitude: Double
    public let longitude: Double
    public let locality: String?
    public let timestampMillis: Int64?

    public init(latitude: Double, longitude: Double, locality: String?, timestampMillis: Int64? = nil) {
        self.latitude = latitude
        self.longitude = longitude
        self.locality = locality
        self.timestampMillis = timestampMillis
    }
}

/// Where the rider is: an input to the query, never a stored preference.
public protocol LocationSource: Sendable {

    /// `nil` when the permission is missing, no provider is enabled, or no fix arrives in time.
    func currentPosition() async -> GeoPosition?

    /// A position no older than `maxAgeMillis`, without falling back to an expired cached fix and
    /// without blocking on reverse geocoding. `nil` when no fresh fix is available.
    func currentFreshPosition(maxAgeMillis: Int64) async -> GeoPosition?
}

extension LocationSource {

    /// A fix from ``currentPosition()`` that is not older than `maxAgeMillis` and not more than a
    /// minute in the future; a fix with no timestamp counts as fresh.
    public func currentFreshPosition(maxAgeMillis: Int64) async -> GeoPosition? {
        guard let position = await currentPosition() else { return nil }
        guard let stamp = position.timestampMillis else { return position }
        let age = WeatherInfo.currentMillis() - stamp
        return stamp > 0 && age <= maxAgeMillis && age >= -60_000 ? position : nil
    }
}

/// The last good reading, so a session opens with weather already in hand instead of waiting for a
/// fetch that takes a couple of seconds.
///
/// ``WeatherInfo`` is `Codable`, so an implementation can store it as one JSON value, for instance
/// in `UserDefaults`; ``WeatherCachePolicy`` holds the rules for what is still good.
public protocol WeatherCache: Sendable {

    /// `nil` when nothing was stored, the stored reading is stale, or the stored data is corrupt.
    func load() async -> WeatherInfo?

    /// Where the last stored reading was taken, whatever its age: the stand-in for a session that
    /// starts with no fix. `nil` when nothing was stored or the reading predates the coordinates
    /// being saved.
    func lastPosition() async -> GeoPosition?

    func save(_ info: WeatherInfo) async
}

/// The rules a ``WeatherCache`` implementation applies to what it stored.
public enum WeatherCachePolicy {

    /// How long a stored reading may be restored: two hours.
    public static let timeToLive: TimeInterval = 2 * 60 * 60

    /// Whether `info` may be restored at `now`. An age below zero is a clock that moved backwards,
    /// not a fresh reading, and it must not discard the reading.
    public static func isFresh(_ info: WeatherInfo, now: Date, timeToLive: TimeInterval = timeToLive) -> Bool {
        let nowMillis = Int64((now.timeIntervalSince1970 * 1000).rounded(.down))
        let age = nowMillis - info.timestamp
        return Double(age) <= timeToLive * 1000
    }

    /// Where `info` was taken, whatever its age; `nil` when its coordinates were never saved. An
    /// empty place name reads as no place name.
    public static func position(of info: WeatherInfo) -> GeoPosition? {
        guard let latitude = info.latitude, let longitude = info.longitude else { return nil }
        return GeoPosition(
            latitude: latitude,
            longitude: longitude,
            locality: info.locationName.isEmpty ? nil : info.locationName
        )
    }
}

/// Owner of the forecast: it keeps the refresh cadence, the published reading and the cache write.
public protocol WeatherSource: Sendable {

    /// The latest reading; `nil` until the first one is restored or fetched.
    var currentWeather: WeatherInfo? { get async }

    /// The current reading now, then every change to it. Equal consecutive values are not repeated.
    func updates() async -> AsyncStream<WeatherInfo?>

    /// Starts the periodic refresh. A second call while one is running does nothing.
    func start() async

    /// Stops the periodic refresh and releases the session, so the next ``start()`` begins afresh.
    func stop() async

    /// Forces a refresh now, past the displacement and staleness rules. Ignored before ``start()``.
    func refresh() async

    /// One tick of the periodic policy, for a host that is woken only briefly: restores the stored
    /// reading if nothing is published yet, then fetches only if the position moved or the reading
    /// went stale. Works without ``start()``. Returns `false` when the attempt failed (no fix, no
    /// answer, or an unusable one) and a retry is worthwhile.
    @discardableResult
    func refreshIfStale() async -> Bool
}
