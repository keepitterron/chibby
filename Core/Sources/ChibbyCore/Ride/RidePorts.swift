// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The phone's position receiver. ``RideFixFeed`` implements it for an app that pushes fixes from a
/// location delegate.
public protocol RidePositionSource: Sendable {

    /// What the recorder needs from now on, replacing the request before it; `nil` when it needs no
    /// more fixes. Called in order, with the recorder locked: it returns at once and does not call
    /// the recorder.
    func request(_ request: GnssRequest?)

    /// A new subscription to every fix measured from now on. A position the platform had cached from
    /// before the request does not belong in it.
    func fixes() -> AsyncStream<Fix>
}

/// Barometric pressure in hPa.
public protocol PressureSource: Sendable {

    /// The sensor runs while the stream is iterated. A subscription ends before the next one begins.
    func readings() -> AsyncStream<Double>
}

/// A ``RidePositionSource`` the app pushes fixes into.
public final class RideFixFeed: RidePositionSource {

    private let subscribers = EventBroadcaster<Fix>(bufferingPolicy: .unbounded)
    private let onRequest: @Sendable (GnssRequest?) -> Void

    /// - Parameter onRequest: starts, adjusts or, on `nil`, stops the platform's receiver. The rules
    ///   of ``RidePositionSource/request(_:)`` apply: hop to the location manager's queue and return.
    public init(onRequest: @escaping @Sendable (GnssRequest?) -> Void) {
        self.onRequest = onRequest
    }

    /// Hands a fix to the recorder. Ignored while nothing is being recorded.
    public func send(_ fix: Fix) { subscribers.emit(fix) }

    public func request(_ request: GnssRequest?) { onRequest(request) }

    public func fixes() -> AsyncStream<Fix> { subscribers.subscribe() }
}

public struct BatteryState: Equatable, Sendable {

    /// 0 to 100, or `nil` when the phone does not say. An unknown level never limits the recording.
    public var percent: Int?
    public var charging: Bool

    public init(percent: Int?, charging: Bool) {
        self.percent = percent
        self.charging = charging
    }
}

/// What the phone is doing, as far as the recorder needs to know.
public struct RideDeviceConditions: Sendable {
    public let battery: ObservableValue<BatteryState>

    /// `true` while the app may read precise location and location services are on. It can change
    /// mid-ride, both ways.
    public let locationAvailable: ObservableValue<Bool>

    public init(battery: ObservableValue<BatteryState>, locationAvailable: ObservableValue<Bool>) {
        self.battery = battery
        self.locationAvailable = locationAvailable
    }
}

/// What the sources already publish during a session, read without knowing the sources. Each closure
/// gives a new subscription.
public struct RideSignals: Sendable {
    public let weather: @Sendable () async -> AsyncStream<WeatherInfo?>
    public let markers: @Sendable () async -> AsyncStream<MarkerKind>

    public init(
        weather: @escaping @Sendable () async -> AsyncStream<WeatherInfo?> = { AsyncStream { $0.finish() } },
        markers: @escaping @Sendable () async -> AsyncStream<MarkerKind> = { AsyncStream { $0.finish() } }
    ) {
        self.weather = weather
        self.markers = markers
    }
}

/// Where the recorder hands its work.
public protocol RideCommandSink: Sendable {

    /// Queues `command` and returns at once. The recorder calls it locked, so it does not call the
    /// recorder back.
    func submit(_ command: RideCommand)
}

/// The session a ride is recorded for.
public struct RideSessionInfo: Equatable, Sendable {

    /// Identifies the motorcycle: a ride only continues on the same one.
    public let vehicleId: String?
    public let vehicleName: String?

    /// A number the app may give its sessions, stored with the segment.
    public let sessionId: Int64?

    public init(vehicleId: String?, vehicleName: String?, sessionId: Int64? = nil) {
        self.vehicleId = vehicleId
        self.vehicleName = vehicleName
        self.sessionId = sessionId
    }
}

public enum LiveRideStatus: Equatable, Sendable {
    case waitingForFix
    case recording

    /// Location is off or not permitted; recording goes on by itself once it is available.
    case locationUnavailable
}

/// The ride being recorded now, for the live screen. Its distance is that of the current segment.
public struct LiveRide: Equatable, Sendable {
    public let segmentId: String
    public let startMillis: Int64
    public let distanceMeters: Double
    public let status: LiveRideStatus

    public init(segmentId: String, startMillis: Int64, distanceMeters: Double, status: LiveRideStatus) {
        self.segmentId = segmentId
        self.startMillis = startMillis
        self.distanceMeters = distanceMeters
        self.status = status
    }
}
