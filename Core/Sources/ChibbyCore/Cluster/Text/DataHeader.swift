// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A header whose words come from data, such as a playlist name, held to what the header bar of the
/// dash has room for.
public enum DataHeader {

    /// The longest header made from data, in characters, the ellipsis included.
    public static let maxCharacters = 18

    private static let ellipsis = "..."

    /// `text` without surrounding white space, ending in "..." when it is cut. The result has at most
    /// ``maxCharacters`` characters and fits ``TextBudget/line``, so the dots of a multi-byte name
    /// survive the encoder. `nil` when there is nothing to show.
    public static func text(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if trimmed.count <= maxCharacters, trimmed.utf8.count <= TextBudget.line.maxBytes {
            return trimmed
        }
        var kept = trimmed.prefix(maxCharacters - ellipsis.count)
        while kept.utf8.count > TextBudget.line.maxBytes - ellipsis.utf8.count || kept.last?.isWhitespace == true {
            kept.removeLast()
        }
        return kept + ellipsis
    }
}
