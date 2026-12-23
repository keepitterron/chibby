// SPDX-License-Identifier: GPL-3.0-or-later

/// What the dash cuts a text field to, and it cuts in silence. The numbers are the codec's own, so
/// a budget cannot drift from the encoder.
public enum TextBudget: Sendable {
    case line
    case popUp

    public var maxBytes: Int {
        switch self {
        case .line: return ProjectionBuffer.maxTextBytes
        case .popUp: return ProjectionBuffer.maxPopupTextBytes
        }
    }

    /// The longest prefix of `text` within the budget, cut between code points: exactly what the
    /// encoder writes.
    public func fit(_ text: String) -> String {
        guard text.utf8.count > maxBytes else { return text }
        return String(decoding: ProjectionBuffer.truncateUtf8(text, maxBytes: maxBytes), as: UTF8.self)
    }
}

/// Everything the dash says in words of its own, named rather than written: a page names the line
/// with one of these and a ``ClusterTextResolver`` says it in a language.
///
/// No arguments, deliberately: a track title or a place name reaches the frame as data, in its own
/// slot, never substituted inside a sentence.
public enum ClusterToken: String, CaseIterable, Sendable {

    // Carousel headers
    case headerWeather
    case headerMusic
    case headerPlaylists
    case headerVolume

    // Standby lines
    case emptyData

    // Music state, the line the live music page shows when the player names no track
    case musicPlaying
    case musicPaused

    // The word between the two numbers of a place in a list, as in "2 of 7"
    case positionOf

    // Volume
    case volumeMute

    public var budget: TextBudget {
        switch self {
        case .headerWeather, .headerMusic, .headerPlaylists, .headerVolume, .emptyData, .musicPlaying, .musicPaused,
             .positionOf, .volumeMute:
            return .line
        }
    }
}
