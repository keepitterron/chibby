import ChibbyCore
import CoreLocation
import CoreMotion
import Foundation
import UIKit

/// Ride recording: ChibbyCore's recorder and store, fed by the phone's GPS, barometer and
/// battery. A ride is recorded while the bike is connected.
final class RideModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var rides: [RideDocument] = []
    @Published private(set) var live: LiveRide?
    @Published private(set) var locationAllowed = false
    @Published private(set) var alwaysAllowed = false

    let settings = ObservableValue(RideSettings())
    private let store: FileRideStore
    private var recorder: RideRecorder!
    private var feed: RideFixFeed!
    private let manager = CLLocationManager()
    private let battery = ObservableValue(BatteryState(percent: nil, charging: false))
    private let located = ObservableValue(false)
    private var watchers: [Task<Void, Never>] = []

    // Touched on the main queue only.
    private var sessionStart: Date?
    private var minInterval: TimeInterval = 0
    private var lastSent: Date?

    /// Create on the main thread: the location manager lives there.
    init(weather: PhoneWeather) {
        let root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("rides", isDirectory: true)
        store = FileRideStore(root: root)
        super.init()

        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false

        feed = RideFixFeed { [weak self] request in
            DispatchQueue.main.async { self?.apply(request) }
        }
        recorder = RideRecorder(sink: store,
                                positions: feed,
                                pressure: CMAltimeter.isRelativeAltitudeAvailable() ? Barometer() : nil,
                                conditions: RideDeviceConditions(battery: battery, locationAvailable: located),
                                signals: RideSignals(weather: { await weather.readings() }),
                                settings: settings)

        UIDevice.current.isBatteryMonitoringEnabled = true
        for name in [UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(readBattery), name: name, object: nil)
        }
        readBattery()
        readAuthorization()

        let store = self.store, recorder: RideRecorder = self.recorder
        watchers.append(Task { @MainActor [weak self] in
            for await rides in store.rideUpdates() { self?.rides = rides }
        })
        watchers.append(Task { @MainActor [weak self] in
            for await live in recorder.liveUpdates() { self?.live = live }
        })
    }

    deinit { watchers.forEach { $0.cancel() } }

    // MARK: Session

    /// The bike connected: record from now on.
    func start(vehicleId: String, vehicleName: String?) {
        sessionStart = Date()
        lastSent = nil
        recorder.start(RideSessionInfo(vehicleId: vehicleId, vehicleName: vehicleName))
    }

    /// The bike disconnected: close the ride and write it out before iOS suspends the app.
    func stop() {
        guard sessionStart != nil else { return }
        sessionStart = nil
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "Chibby ride save") {
            UIApplication.shared.endBackgroundTask(task)
        }
        recorder.stop(reason: "DISCONNECT")
        let store = self.store
        Task { @MainActor in
            await store.flush()
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    // MARK: Library

    func load(_ id: String) async -> LoadedRide? {
        await store.load(id)
    }

    func delete(_ id: String) {
        store.submit(.delete(rideId: id))
    }

    func setFavorite(_ id: String, _ favorite: Bool) {
        store.submit(.setFavorite(rideId: id, favorite: favorite))
    }

    func rename(_ id: String, _ title: String) {
        store.submit(.rename(rideId: id, title: title))
    }

    /// Writes the ride as a GPX file in the temporary folder, to hand to the share sheet.
    func exportGpx(_ ride: LoadedRide) -> URL? {
        let settings = self.settings.value
        let text = RideExporter.write(ride, format: .gpx, settings: settings)
        let name = RideExporter.fileName(for: ride, fileExtension: RideExportFormat.gpx.fileExtension, settings: settings)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    /// Asks for location when the phone is locked too, which recording from a pocket needs.
    func requestAlwaysLocation() {
        manager.requestAlwaysAuthorization()
    }

    // MARK: Location

    private func apply(_ request: GnssRequest?) {
        guard let request else {
            manager.stopUpdatingLocation()
            manager.allowsBackgroundLocationUpdates = false
            return
        }
        minInterval = Double(request.intervalMillis) / 1000
        manager.distanceFilter = request.minDistanceMeters > 0 ? request.minDistanceMeters : kCLDistanceFilterNone
        guard located.value else { return }
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
    }

    private func readAuthorization() {
        let status = manager.authorizationStatus
        alwaysAllowed = status == .authorizedAlways
        locationAllowed = alwaysAllowed || status == .authorizedWhenInUse
        let wasLocated = located.value
        located.value = locationAllowed
        if locationAllowed, !wasLocated, sessionStart != nil {
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
            manager.startUpdatingLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        readAuthorization()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let sessionStart else { return }
        for location in locations where location.horizontalAccuracy >= 0 && location.timestamp >= sessionStart {
            // The receiver has no interval setting: thin the fixes to the one asked for.
            if let lastSent, location.timestamp.timeIntervalSince(lastSent) < minInterval * 0.8 { continue }
            lastSent = location.timestamp
            feed.send(Fix(timeMillis: Int64(location.timestamp.timeIntervalSince1970 * 1000),
                          latitude: location.coordinate.latitude,
                          longitude: location.coordinate.longitude,
                          altitudeMeters: location.verticalAccuracy > 0 ? location.altitude : nil,
                          altitudeIsMsl: true,
                          speedMps: location.speed >= 0 ? location.speed : nil,
                          bearingDegrees: location.course >= 0 ? location.course : nil,
                          horizontalAccuracyMeters: location.horizontalAccuracy,
                          verticalAccuracyMeters: location.verticalAccuracy > 0 ? location.verticalAccuracy : nil))
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    // MARK: Battery

    @objc private func readBattery() {
        let device = UIDevice.current
        let level = device.batteryLevel
        battery.value = BatteryState(percent: level < 0 ? nil : Int((level * 100).rounded()),
                                     charging: device.batteryState == .charging || device.batteryState == .full)
    }
}

/// The phone's barometer, in hPa, for climbs and descents.
private final class Barometer: PressureSource, @unchecked Sendable {
    func readings() -> AsyncStream<Double> {
        AsyncStream { continuation in
            let altimeter = CMAltimeter()
            altimeter.startRelativeAltitudeUpdates(to: .main) { data, _ in
                if let data { continuation.yield(data.pressure.doubleValue * 10) }
            }
            continuation.onTermination = { _ in altimeter.stopRelativeAltitudeUpdates() }
        }
    }
}
