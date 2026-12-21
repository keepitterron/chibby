import ChibbyCore
import CoreLocation
import Foundation

/// The weather the dash's weather page shows: ChibbyCore's forecast source, fed by the
/// phone's location, network and storage.
final class PhoneWeather: WeatherPageSource, @unchecked Sendable {
    private let source: DefaultWeatherSource
    private let lock = NSLock()
    private var model: WeatherPageModel?
    private var observers: [UUID: AsyncStream<Void>.Continuation] = [:]
    private var updates: Task<Void, Never>?

    /// Create on the main thread: the location manager lives there.
    init() {
        let country = Locale.current.region?.identifier ?? ""
        let source = DefaultWeatherSource(locationSource: PhoneLocation(),
                                          httpClient: URLSessionHttp(),
                                          cache: DefaultsWeatherCache(),
                                          temperatureUnit: .resolve(chosen: nil, country: country))
        self.source = source
        updates = Task { [weak self] in
            await source.start()
            for await info in await source.updates() {
                self?.publish(info)
            }
        }
    }

    deinit { updates?.cancel() }

    var currentWeather: WeatherPageModel? { lock.withLock { model } }

    func refresh() {
        Task { await source.refresh() }
    }

    /// For the short wakes the bike gives us in the background: fetches only when the
    /// reading is old or the bike has moved.
    func refreshIfStale() {
        Task { await source.refreshIfStale() }
    }

    /// The full readings, for the ride log: the current one, then every change.
    func readings() async -> AsyncStream<WeatherInfo?> {
        await source.updates()
    }

    func changes() -> AsyncStream<Void> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        lock.withLock { observers[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            self.lock.withLock { self.observers[id] = nil }
        }
        return stream
    }

    private func publish(_ info: WeatherInfo?) {
        let new = info.map(Self.pageModel)
        let listeners: [AsyncStream<Void>.Continuation] = lock.withLock {
            guard model != new else { return [] }
            model = new
            return Array(observers.values)
        }
        listeners.forEach { $0.yield() }
    }

    private static func pageModel(_ info: WeatherInfo) -> WeatherPageModel {
        WeatherPageModel(
            locationName: info.locationName,
            temperature: info.temperature,
            temperatureUnit: info.temperatureUnit,
            caption: EnglishClusterText.weatherCaption(String(describing: info.caption)),
            condition: condition(info.type),
            hourly: info.hourly.map {
                WeatherPageSlot(time: Date(timeIntervalSince1970: Double($0.timestamp) / 1000),
                                temperature: $0.temperature,
                                condition: condition($0.type))
            })
    }

    private static func condition(_ type: WeatherConditionType) -> WeatherPageCondition {
        WeatherPageCondition(rawValue: String(describing: type)) ?? .unknown
    }
}

private struct URLSessionHttp: HttpGetClient {
    struct BadStatus: Error { let code: Int }

    func get(_ url: String) async throws -> String {
        guard let target = URL(string: url) else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(from: target)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw BadStatus(code: http.statusCode)
        }
        return String(decoding: data, as: UTF8.self)
    }
}

/// The last good reading, as JSON in UserDefaults.
private struct DefaultsWeatherCache: WeatherCache {
    private static let key = "lastWeather"

    private func stored() -> WeatherInfo? {
        guard let data = UserDefaults.standard.data(forKey: Self.key) else { return nil }
        return try? JSONDecoder().decode(WeatherInfo.self, from: data)
    }

    func load() async -> WeatherInfo? {
        guard let info = stored(), WeatherCachePolicy.isFresh(info, now: Date()) else { return nil }
        return info
    }

    func lastPosition() async -> GeoPosition? {
        stored().flatMap(WeatherCachePolicy.position(of:))
    }

    func save(_ info: WeatherInfo) async {
        guard let data = try? JSONEncoder().encode(info) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}

/// Coarse location while the app is in use. In the background iOS gives no new fix, and
/// the forecast source falls back to where the last reading was taken.
private final class PhoneLocation: NSObject, LocationSource, CLLocationManagerDelegate, @unchecked Sendable {
    private let manager = CLLocationManager()
    private var fixWaiters: [CheckedContinuation<CLLocation?, Never>] = []
    private var authorizationWaiters: [CheckedContinuation<Void, Never>] = []
    private var named: (place: CLLocation, locality: String)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func currentPosition() async -> GeoPosition? {
        guard let fix = await fix() else { return nil }
        return GeoPosition(latitude: fix.coordinate.latitude,
                           longitude: fix.coordinate.longitude,
                           locality: await locality(of: fix),
                           timestampMillis: Int64(fix.timestamp.timeIntervalSince1970 * 1000))
    }

    @MainActor
    private func fix() async -> CLLocation? {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
            await withCheckedContinuation { authorizationWaiters.append($0) }
        }
        guard manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways
        else { return nil }
        if let last = manager.location, last.timestamp.timeIntervalSinceNow > -600 { return last }
        return await withCheckedContinuation { continuation in
            fixWaiters.append(continuation)
            guard fixWaiters.count == 1 else { return }
            manager.requestLocation()
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.deliver(nil) }
        }
    }

    @MainActor
    private func locality(of fix: CLLocation) async -> String? {
        if let named, named.place.distance(from: fix) < 2000 { return named.locality }
        guard let name = try? await CLGeocoder().reverseGeocodeLocation(fix).first?.locality else { return nil }
        named = (fix, name)
        return name
    }

    private func deliver(_ location: CLLocation?) {
        let waiting = fixWaiters
        fixWaiters = []
        waiting.forEach { $0.resume(returning: location) }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager.authorizationStatus != .notDetermined else { return }
        let waiting = authorizationWaiters
        authorizationWaiters = []
        waiting.forEach { $0.resume() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        deliver(locations.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        deliver(manager.location)
    }
}
