// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Adapts text to what a cluster can draw. A protocol so that a transliterating implementation
/// (romanizing Thai, Korean, Lao) can replace the default when a cluster needs it.
public protocol TextSanitizer: Sendable {
    /// `segmentDisplay` false means a colour cluster, or none identified yet: leave text as is.
    func sanitize(_ text: String, segmentDisplay: Bool) -> String
}

/// Strips diacritics and maps non-ASCII characters to standard Latin equivalents for segment / LCD
/// motorcycle clusters that lack fonts for Unicode scripts.
public struct AsciiFoldingTextSanitizer: TextSanitizer {

    public init() {}

    public func sanitize(_ text: String, segmentDisplay: Bool) -> String {
        if !segmentDisplay || text.isEmpty { return text }
        return toAscii(text)
    }

    public func toAscii(_ text: String, fallbackChar: Character = "?") -> String {
        if text.isEmpty { return text }

        var replaced = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if let direct = Self.directReplacements[scalar] {
                replaced.append(contentsOf: direct.unicodeScalars)
            } else {
                replaced.append(scalar)
            }
        }

        // Canonical decomposition (NFD), then drop the Combining Diacritical Marks block.
        let normalized = String(replaced).decomposedStringWithCanonicalMapping
        let stripped = normalized.unicodeScalars.filter { !Self.combiningDiacriticalMarks.contains($0.value) }

        // By code point: a character outside the basic plane becomes one fallback, not two.
        var ascii = ""
        for scalar in stripped {
            let value = scalar.value
            if (32...126).contains(value) || value == 0x0A || value == 0x0D || value == 0x09 {
                ascii.unicodeScalars.append(scalar)
            } else {
                ascii.append(fallbackChar)
            }
        }

        // A deleting replacement (the degree sign) can empty a non-empty string, and
        // ProjectionBuffer.putTlvText refuses empty text with a ColorId present.
        return ascii.isEmpty ? String(fallbackChar) : ascii
    }

    /// The `InCombiningDiacriticalMarks` Unicode block.
    private static let combiningDiacriticalMarks: ClosedRange<UInt32> = 0x0300...0x036F

    private static let directReplacements: [Unicode.Scalar: String] = [
        "\u{2014}": "-",   // em dash
        "\u{2013}": "-",   // en dash
        "\u{2015}": "-",   // horizontal bar
        "\u{00AB}": "\"",  // «
        "\u{00BB}": "\"",  // »
        "\u{201C}": "\"",  // left double quotation mark
        "\u{201D}": "\"",  // right double quotation mark
        "\u{2018}": "'",   // left single quotation mark
        "\u{2019}": "'",   // right single quotation mark
        // A temperature reads `24C` on a segment cluster, never `24?C`: the degree sign is not a
        // diacritic, so without this it would fall through to the fallback character.
        "\u{00B0}": "",    // degree sign
        "\u{00BA}": "o",   // masculine ordinal indicator
        "\u{00AA}": "a",   // feminine ordinal indicator
        "\u{2116}": "No",  // numero sign
        "\u{2026}": "...", // horizontal ellipsis
    ]
}
