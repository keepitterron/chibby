// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

public struct DecodedEvents: Equatable, Sendable {
    public let events: [RideEvent]
    public let corruptLines: Int

    public init(events: [RideEvent], corruptLines: Int) {
        self.events = events
        self.corruptLines = corruptLines
    }
}

/// `events.ndjson`: one event per line. A line that does not parse is skipped and counted, never
/// fatal.
public enum RideEventCodec {

    /// The event as one line, without its line break.
    public static func encodeLine(_ event: RideEvent) throws -> String { try RideJson.encode(event) }

    public static func decodeLines(_ text: String) -> DecodedEvents {
        let newline = UInt8(ascii: "\n")
        let carriageReturn = UInt8(ascii: "\r")
        var events: [RideEvent] = []
        var corrupt = 0
        for line in text.utf8.split(whereSeparator: { $0 == newline || $0 == carriageReturn }) {
            let line = String(decoding: line, as: UTF8.self)
            if line.isBlank { continue }
            if let event: RideEvent = try? RideJson.decode(line) {
                events.append(event)
            } else {
                corrupt += 1
            }
        }
        return DecodedEvents(events: events, corruptLines: corrupt)
    }
}
