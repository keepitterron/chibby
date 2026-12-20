// SPDX-License-Identifier: GPL-3.0-or-later

/// Low-level field writers shared by every frame encoder.
public enum ProjectionBuffer {

    /// Byte budget of one line of screen text.
    public static let maxTextBytes = 30

    /// Byte budget of popup text.
    public static let maxPopupTextBytes = 90

    /// Writes the length alone (0x00) when `text` is empty or nil (`colorId` must be nil),
    /// otherwise length + truncated UTF-8 bytes + `colorId.id` (`colorId` must not be nil).
    public static func putTlvText(
        _ out: inout [UInt8],
        text: String?,
        colorId: ColorId?,
        maxBytes: Int
    ) throws {
        if let text, !text.isEmpty {
            guard let colorId else {
                throw ProjectionError("ColorId must not be null when text is present")
            }
            let truncatedBytes = truncateUtf8(text, maxBytes: maxBytes)
            out.append(UInt8(truncatingIfNeeded: truncatedBytes.count))
            out.append(contentsOf: truncatedBytes)
            out.append(colorId.id)
        } else {
            try require(colorId == nil, "ColorId must be null when text is empty")
            out.append(0x00)
        }
    }

    /// Writes nothing when `id` is nil: the field disappears from the frame. A 0x00 in its place
    /// shifts every later offset and the cluster rejects the frame.
    public static func putIdOrOmit(_ out: inout [UInt8], _ id: UInt8?) {
        if let id {
            out.append(id)
        }
    }

    /// Writes `id`, or an explicit 0x00 when it is nil.
    public static func putIdOrZero(_ out: inout [UInt8], _ id: UInt8?) {
        out.append(id ?? 0x00)
    }

    /// The UTF-8 bytes of the longest prefix of `text` that fits in `maxBytes`. Truncates by
    /// Unicode code points so no multi-byte character is cut in half.
    public static func truncateUtf8(_ text: String, maxBytes: Int) -> [UInt8] {
        var bytes: [UInt8] = []
        for scalar in text.unicodeScalars {
            let encoded = Array(String(scalar).utf8)
            if bytes.count + encoded.count > maxBytes {
                break
            }
            bytes.append(contentsOf: encoded)
        }
        return bytes
    }

    /// Present when non-nil and different from 0 (`IC_NONE`).
    public static func isPresent(_ id: Int?) -> Bool {
        guard let id else { return false }
        return id != 0
    }

    /// Present when non-nil and different from `IconId.icNone`.
    public static func isPresent(_ iconId: IconId?) -> Bool {
        guard let iconId else { return false }
        return iconId != .icNone
    }
}
