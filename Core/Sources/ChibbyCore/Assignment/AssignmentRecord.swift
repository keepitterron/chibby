// SPDX-License-Identifier: GPL-3.0-or-later

/// The 16-bit id that correlates a written assignment record with the result the dash sends back.
/// It travels high byte first.
public struct RequestId16: Hashable, Sendable {
    public let lo: UInt8
    public let hi: UInt8

    public init(lo: UInt8, hi: UInt8) {
        self.lo = lo
        self.hi = hi
    }

    /// Builds an id from the low 16 bits of `value`.
    public init(_ value: Int) {
        self.lo = UInt8(truncatingIfNeeded: value)
        self.hi = UInt8(truncatingIfNeeded: value >> 8)
    }

    /// The id as a number, `hi << 8 | lo`.
    public var intValue: Int { (Int(hi) << 8) | Int(lo) }

    /// The two bytes in wire order, high byte first.
    public var bytesOnWire: [UInt8] { [hi, lo] }
}

/// One write to Assignment.Control.
public enum AssignmentRecord: Hashable, Sendable {

    /// Function record, 5 bytes: `[0x01, idHi, idLo, functionId, mode]`.
    case function(requestId: RequestId16, functionId: FunctionId, mode: UInt8 = AssignmentRecord.modeDefault)

    /// Function record carrying a HID usage, 8 bytes:
    /// `[0x01, idHi, idLo, functionId, 0x01, usagePage, usage, trailer]`.
    case functionHid(
        requestId: RequestId16,
        functionId: FunctionId,
        usagePage: UInt8 = AssignmentRecord.hidPageKeyboard,
        usage: UInt8 = AssignmentRecord.hidUsageVolumeUp,
        trailer: UInt8 = 0x00
    )

    /// Palette slot record, 7 bytes: `[0x02, idHi, idLo, colorId, R, G, B]`. The slot is a ``ColorId``,
    /// so no id above 18 can be expressed.
    case color(requestId: RequestId16, colorId: ColorId, rgb: RGB)

    /// End-of-batch sentinel, the single byte `0x03`. It is written on its own after the batch.
    case endAssignment

    public static let recordFunction: UInt8 = 0x01
    public static let recordColor: UInt8 = 0x02
    public static let recordEnd: UInt8 = 0x03
    public static let modeDefault: UInt8 = 0x02
    public static let modeHid: UInt8 = 0x01
    public static let hidPageKeyboard: UInt8 = 0x07
    public static let hidUsageVolumeUp: UInt8 = 0x80
    public static let hidUsageVolumeDown: UInt8 = 0x81

    /// Correlates the record with its result; `nil` for the end sentinel.
    public var requestId: RequestId16? {
        switch self {
        case .function(let id, _, _), .functionHid(let id, _, _, _, _), .color(let id, _, _):
            return id
        case .endAssignment:
            return nil
        }
    }

    /// The bytes to write.
    public func encode() -> [UInt8] {
        switch self {
        case let .function(id, functionId, mode):
            return [Self.recordFunction] + id.bytesOnWire + [functionId.value, mode]
        case let .functionHid(id, functionId, usagePage, usage, trailer):
            return [Self.recordFunction] + id.bytesOnWire
                + [functionId.value, Self.modeHid, usagePage, usage, trailer]
        case let .color(id, colorId, rgb):
            return [Self.recordColor] + id.bytesOnWire + [colorId.id, rgb.red, rgb.green, rgb.blue]
        case .endAssignment:
            return [Self.recordEnd]
        }
    }
}
