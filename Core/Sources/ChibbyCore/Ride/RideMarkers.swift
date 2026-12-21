// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The phone call, as far as a marker needs to know.
public enum RideCallState: Equatable, Sendable {
    case idle
    case ringing
    case active
}

/// What tells one track from another. It is compared, never stored.
public struct RideTrackIdentity: Equatable, Sendable {
    public let title: String
    public let artist: String

    public init(title: String, artist: String) {
        self.title = title
        self.artist = artist
    }
}

/// What the sources publish anyway, turned into ride markers: what happened and when, never who
/// called or which track played.
public enum RideMarkers {

    /// The markers of every given source, merged. Ends when all of them have ended.
    public static func of(
        calls: AsyncStream<RideCallState>? = nil,
        navigating: AsyncStream<Bool>? = nil,
        tracks: AsyncStream<RideTrackIdentity>? = nil
    ) -> AsyncStream<MarkerKind> {
        AsyncStream { continuation in
            let task = Task {
                await withTaskGroup(of: Void.self) { group in
                    if let calls { group.addTask { await follow(calls, CallMarkers(), continuation) } }
                    if let navigating {
                        group.addTask { await follow(navigating, NavigationMarkers(), continuation) }
                    }
                    if let tracks { group.addTask { await follow(tracks, TrackMarkers(), continuation) } }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Feeds every change of `values` to `rule`; a repeated value is no change.
    private static func follow<Rule: MarkerRule>(
        _ values: AsyncStream<Rule.Value>,
        _ rule: Rule,
        _ continuation: AsyncStream<MarkerKind>.Continuation
    ) async {
        var rule = rule
        var previous: Rule.Value?
        for await value in values where value != previous {
            if let marker = rule.marker(for: value, isFirst: previous == nil) { continuation.yield(marker) }
            previous = value
        }
    }

    private protocol MarkerRule: Sendable {
        associatedtype Value: Equatable & Sendable
        mutating func marker(for value: Value, isFirst: Bool) -> MarkerKind?
    }

    private struct CallMarkers: MarkerRule {
        var rang = false

        mutating func marker(for value: RideCallState, isFirst: Bool) -> MarkerKind? {
            switch value {
            case .ringing:
                rang = true
                return .callIncoming
            case .active:
                return rang ? .callAnswered : .callOutgoing
            case .idle:
                rang = false
                return nil
            }
        }
    }

    /// Guidance already running when the ride starts counts as started; none running at the start
    /// says nothing.
    private struct NavigationMarkers: MarkerRule {
        func marker(for value: Bool, isFirst: Bool) -> MarkerKind? {
            if value { return .navStarted }
            return isFirst ? nil : .navEnded
        }
    }

    /// The track playing when the ride starts is not a change.
    private struct TrackMarkers: MarkerRule {
        func marker(for value: RideTrackIdentity, isFirst: Bool) -> MarkerKind? {
            isFirst || value.title.isBlank ? nil : .musicTrackChanged
        }
    }
}
