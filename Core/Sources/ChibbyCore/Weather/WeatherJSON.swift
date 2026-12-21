// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A parsed JSON document that keeps every number as the literal text it was written with.
///
/// The forecast parser needs the text: `2` is a usable weather code and `2.0` is not, a number and
/// a quoted number read the same, and neither is guaranteed by a decoder that turns numbers into
/// `Double` first.
indirect enum WeatherJSON: Equatable {
    case object([String: WeatherJSON])
    case array([WeatherJSON])
    case string(String)
    case number(String)
    case bool(Bool)
    case null

    /// The structural failure of a primitive read on an object or an array.
    struct NotPrimitive: Error {}

    /// The text of a primitive: a string as is, a number as written, `true`/`false`, and `null` as
    /// the four letters. Throws for an object or an array.
    var primitiveContent: String {
        get throws {
            switch self {
            case .string(let text): return text
            case .number(let literal): return literal
            case .bool(let value): return value ? "true" : "false"
            case .null: return "null"
            case .object, .array: throw NotPrimitive()
            }
        }
    }

    /// Parses a complete document, or returns `nil` when `text` is not strict JSON.
    static func parse(_ text: String) -> WeatherJSON? {
        var parser = Parser(Array(text.unicodeScalars))
        guard let value = parser.parseValue() else { return nil }
        parser.skipWhitespace()
        return parser.atEnd ? value : nil
    }

    private struct Parser {
        let scalars: [Unicode.Scalar]
        var index = 0
        var depth = 0

        init(_ scalars: [Unicode.Scalar]) { self.scalars = scalars }

        var atEnd: Bool { index >= scalars.count }

        mutating func skipWhitespace() {
            while index < scalars.count, [" ", "\n", "\r", "\t"].contains(scalars[index]) { index += 1 }
        }

        mutating func parseValue() -> WeatherJSON? {
            skipWhitespace()
            guard index < scalars.count else { return nil }
            switch scalars[index] {
            case "{": return parseObject()
            case "[": return parseArray()
            case "\"": return parseString().map(WeatherJSON.string)
            case "t": return literal("true", .bool(true))
            case "f": return literal("false", .bool(false))
            case "n": return literal("null", .null)
            default: return parseNumber()
            }
        }

        mutating func literal(_ word: String, _ value: WeatherJSON) -> WeatherJSON? {
            let expected = Array(word.unicodeScalars)
            guard index + expected.count <= scalars.count,
                  Array(scalars[index..<index + expected.count]) == expected else { return nil }
            index += expected.count
            return value
        }

        mutating func parseNumber() -> WeatherJSON? {
            let start = index
            if index < scalars.count, scalars[index] == "-" { index += 1 }
            guard index < scalars.count else { return nil }
            if scalars[index] == "0" {
                index += 1
            } else if isDigit(scalars[index]) {
                while index < scalars.count, isDigit(scalars[index]) { index += 1 }
            } else {
                return nil
            }
            if index < scalars.count, scalars[index] == "." {
                index += 1
                guard index < scalars.count, isDigit(scalars[index]) else { return nil }
                while index < scalars.count, isDigit(scalars[index]) { index += 1 }
            }
            if index < scalars.count, scalars[index] == "e" || scalars[index] == "E" {
                index += 1
                if index < scalars.count, scalars[index] == "+" || scalars[index] == "-" { index += 1 }
                guard index < scalars.count, isDigit(scalars[index]) else { return nil }
                while index < scalars.count, isDigit(scalars[index]) { index += 1 }
            }
            var text = String.UnicodeScalarView()
            text.append(contentsOf: scalars[start..<index])
            return .number(String(text))
        }

        func isDigit(_ scalar: Unicode.Scalar) -> Bool { scalar.value >= 0x30 && scalar.value <= 0x39 }

        mutating func parseString() -> String? {
            guard index < scalars.count, scalars[index] == "\"" else { return nil }
            index += 1
            var result = String.UnicodeScalarView()
            while index < scalars.count {
                let scalar = scalars[index]
                index += 1
                switch scalar {
                case "\"":
                    return String(result)
                case "\\":
                    guard index < scalars.count else { return nil }
                    let escape = scalars[index]
                    index += 1
                    switch escape {
                    case "\"": result.append("\"")
                    case "\\": result.append("\\")
                    case "/": result.append("/")
                    case "b": result.append("\u{08}")
                    case "f": result.append("\u{0C}")
                    case "n": result.append("\n")
                    case "r": result.append("\r")
                    case "t": result.append("\t")
                    case "u":
                        guard var unit = parseHex4() else { return nil }
                        if (0xD800...0xDBFF).contains(unit) {
                            guard index + 1 < scalars.count, scalars[index] == "\\", scalars[index + 1] == "u" else {
                                return nil
                            }
                            index += 2
                            guard let low = parseHex4(), (0xDC00...0xDFFF).contains(low) else { return nil }
                            unit = 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00)
                        } else if (0xDC00...0xDFFF).contains(unit) {
                            return nil
                        }
                        guard let decoded = Unicode.Scalar(unit) else { return nil }
                        result.append(decoded)
                    default:
                        return nil
                    }
                default:
                    if scalar.value < 0x20 { return nil }
                    result.append(scalar)
                }
            }
            return nil
        }

        mutating func parseHex4() -> UInt32? {
            guard index + 4 <= scalars.count else { return nil }
            var value: UInt32 = 0
            for offset in 0..<4 {
                guard let digit = Character(scalars[index + offset]).hexDigitValue else { return nil }
                value = value * 16 + UInt32(digit)
            }
            index += 4
            return value
        }

        mutating func parseArray() -> WeatherJSON? {
            index += 1
            depth += 1
            defer { depth -= 1 }
            guard depth <= 512 else { return nil }
            var items: [WeatherJSON] = []
            skipWhitespace()
            if index < scalars.count, scalars[index] == "]" {
                index += 1
                return .array(items)
            }
            while true {
                guard let item = parseValue() else { return nil }
                items.append(item)
                skipWhitespace()
                guard index < scalars.count else { return nil }
                if scalars[index] == "," {
                    index += 1
                } else if scalars[index] == "]" {
                    index += 1
                    return .array(items)
                } else {
                    return nil
                }
            }
        }

        mutating func parseObject() -> WeatherJSON? {
            index += 1
            depth += 1
            defer { depth -= 1 }
            guard depth <= 512 else { return nil }
            var members: [String: WeatherJSON] = [:]
            skipWhitespace()
            if index < scalars.count, scalars[index] == "}" {
                index += 1
                return .object(members)
            }
            while true {
                skipWhitespace()
                guard let key = parseString() else { return nil }
                skipWhitespace()
                guard index < scalars.count, scalars[index] == ":" else { return nil }
                index += 1
                guard let value = parseValue() else { return nil }
                members[key] = value
                skipWhitespace()
                guard index < scalars.count else { return nil }
                if scalars[index] == "," {
                    index += 1
                } else if scalars[index] == "}" {
                    index += 1
                    return .object(members)
                } else {
                    return nil
                }
            }
        }
    }
}

/// Text-to-number conversions with the leniency of a plain string-to-number read: `nil` when the
/// text is not a number of that kind, never a crash.
enum WeatherNumber {

    /// A decimal or exponent number, optionally signed and with a trailing `f`/`d`, or `NaN` or
    /// `Infinity`; surrounding whitespace is ignored.
    static func double(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed {
        case "NaN", "+NaN", "-NaN": return .nan
        case "Infinity", "+Infinity": return .infinity
        case "-Infinity": return -.infinity
        default: break
        }
        let pattern = "^[+-]?([0-9]+\\.?[0-9]*|\\.[0-9]+)([eE][+-]?[0-9]+)?[fFdD]?$"
        guard trimmed.range(of: pattern, options: .regularExpression) != nil else { return nil }
        var body = trimmed
        if let last = body.last, "fFdD".contains(last) { body.removeLast() }
        return Double(body)
    }

    /// An optionally signed run of ASCII digits that fits 32 bits.
    static func int(_ text: String) -> Int? {
        guard text.range(of: "^[+-]?[0-9]+$", options: .regularExpression) != nil else { return nil }
        return Int32(text).map(Int.init)
    }

    /// An optionally signed run of ASCII digits that fits 64 bits.
    static func long(_ text: String) -> Int64? {
        guard text.range(of: "^[+-]?[0-9]+$", options: .regularExpression) != nil else { return nil }
        return Int64(text)
    }

    /// Rounds half up (towards positive infinity) and clamps to the 32-bit range; `nil` for NaN.
    static func roundedToInt(_ value: Double) -> Int? {
        if value.isNaN { return nil }
        let rounded = (value + 0.5).rounded(.down)
        if rounded >= Double(Int32.max) { return Int(Int32.max) }
        if rounded <= Double(Int32.min) { return Int(Int32.min) }
        return Int(rounded)
    }
}
