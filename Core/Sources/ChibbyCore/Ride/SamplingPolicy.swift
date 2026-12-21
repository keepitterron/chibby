// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// How hard the rider wants the receiver to work. Its raw values are the stored spelling.
public enum RideGnssMode: String, CaseIterable, Codable, Sendable {
    case precise = "PRECISE"
    case balanced = "BALANCED"
    case saver = "SAVER"
}

/// What the recorder asks of the receiver; the position source translates it to platform settings.
public struct GnssRequest: Equatable, Hashable, Codable, Sendable {
    public let intervalMillis: Int64
    public let minDistanceMeters: Double

    /// How long the receiver may hold fixes back to deliver them in one batch; 0 means one by one.
    public let maxUpdateDelayMillis: Int64

    public init(intervalMillis: Int64, minDistanceMeters: Double, maxUpdateDelayMillis: Int64 = 0) {
        self.intervalMillis = intervalMillis
        self.minDistanceMeters = minDistanceMeters
        self.maxUpdateDelayMillis = maxUpdateDelayMillis
    }
}

public enum SamplingDecision: Equatable, Sendable {
    case request(GnssRequest)

    /// The battery is too low to keep the receiver on: close the segment and stop asking.
    case closeLowBattery
}

public struct SamplingInput: Equatable, Sendable {
    public var mode: RideGnssMode
    public var charging: Bool

    /// 0 to 100, or `nil` when the level is unknown, which limits nothing.
    public var batteryPercent: Int?
    public var motion: MotionState
    public var stoppedForMillis: Int64

    public init(
        mode: RideGnssMode,
        charging: Bool,
        batteryPercent: Int?,
        motion: MotionState,
        stoppedForMillis: Int64
    ) {
        self.mode = mode
        self.charging = charging
        self.batteryPercent = batteryPercent
        self.motion = motion
        self.stoppedForMillis = stoppedForMillis
    }
}

/// The sampling table of the ride log, evaluated top to bottom: charging, critical battery, low
/// battery, then the rider's mode. Saving comes from what is done while stopped, not from going from
/// one to three seconds while riding.
public enum SamplingPolicy {

    public static let criticalBatteryPercent = 5
    public static let lowBatteryPercent = 15
    public static let longStopMillis: Int64 = 180_000

    public static func decide(_ input: SamplingInput) -> SamplingDecision {
        if input.charging { return request(1_000) }
        let battery = input.batteryPercent ?? 100
        if battery <= criticalBatteryPercent { return .closeLowBattery }
        let mode = battery <= lowBatteryPercent ? .saver : input.mode
        let longStop = input.motion == .stopped && input.stoppedForMillis >= longStopMillis
        switch mode {
        case .precise: return request(1_000)
        case .balanced: return request(longStop ? 10_000 : 1_000)
        case .saver: return longStop ? request(30_000) : request(3_000, distance: 10)
        }
    }

    private static func request(_ interval: Int64, distance: Double = 0) -> SamplingDecision {
        .request(GnssRequest(intervalMillis: interval, minDistanceMeters: distance))
    }
}
