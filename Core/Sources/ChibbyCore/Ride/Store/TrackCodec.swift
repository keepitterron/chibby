// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A decoded `track.bin`: when it was created and its fixes, in file order.
public struct Track: Equatable, Sendable {
    public let createdMillis: Int64
    public let fixes: [Fix]

    public init(createdMillis: Int64, fixes: [Fix]) {
        self.createdMillis = createdMillis
        self.fixes = fixes
    }
}

public enum TrackError: Error, Equatable, Sendable {

    /// Written by a version of the format this one cannot read.
    case unsupportedVersion(Int)

    /// Not a track at all, or one whose header is damaged.
    case invalid(String)
}

/// `track.bin` version 1, little-endian: a 16-byte header (`OSRT`, version, record size, creation
/// time) and fixed 32-byte records. An absent field is a sentinel, never a zero.
///
/// | Bytes | Field |
/// |---|---|
/// | 0–7 | time, epoch ms |
/// | 8–15 | latitude and longitude, 1e-7 degrees |
/// | 16–19 | altitude, cm |
/// | 20–23 | speed, cm/s, and bearing, 0.01 degrees |
/// | 24–27 | horizontal and vertical accuracy, dm |
/// | 28 | flags: 1 altitude above sea level, 2 speed present |
/// | 29 | satellites |
/// | 30–31 | pressure, 0.1 hPa |
public enum TrackCodec {

    public static let version = 1
    public static let headerSize = 16
    public static let recordSize = 32

    private static let magic: [UInt8] = Array("OSRT".utf8)
    private static let noAltitude = Int32.min
    private static let noU16 = UInt16.max
    private static let noU8 = UInt8.max
    private static let flagMsl: UInt8 = 0x01
    private static let flagDoppler: UInt8 = 0x02

    /// No clock gives a time outside this many milliseconds of the epoch; a record that does is damaged.
    private static let maxTimeMillis: Int64 = 100_000_000_000_000

    public static func header(createdMillis: Int64) -> Data {
        var out = Data(capacity: headerSize)
        out.append(contentsOf: magic)
        append(UInt16(version), to: &out)
        append(UInt16(recordSize), to: &out)
        append(createdMillis, to: &out)
        return out
    }

    public static func encode(_ fix: Fix) -> Data {
        let altitude = fix.altitudeMeters.flatMap { $0.isFinite ? RideRounding.int32($0 * 100) : nil }
        var flags: UInt8 = 0
        if altitude != nil && fix.altitudeIsMsl { flags |= flagMsl }
        if fix.speedMps != nil { flags |= flagDoppler }

        var out = Data(capacity: recordSize)
        append(fix.timeMillis, to: &out)
        append(RideRounding.int32(fix.latitude * 1e7), to: &out)
        append(RideRounding.int32(fix.longitude * 1e7), to: &out)
        append(altitude ?? noAltitude, to: &out)
        append(u16(fix.speedMps, scale: 100), to: &out)
        append(u16(fix.bearingDegrees, scale: 100), to: &out)
        append(u16(fix.horizontalAccuracyMeters, scale: 10), to: &out)
        append(u16(fix.verticalAccuracyMeters, scale: 10), to: &out)
        out.append(flags)
        out.append(fix.satellites.map { UInt8(min(max($0, 0), Int(noU8) - 1)) } ?? noU8)
        append(u16(fix.pressureHpa, scale: 10), to: &out)
        return out
    }

    /// The bytes of whole records: what is left over is a record cut by the death of the process.
    public static func completeLength(_ size: Int) -> Int {
        size < headerSize ? size : headerSize + (size - headerSize) / recordSize * recordSize
    }

    /// Reads every whole record. A record whose time is not a date is damaged and skipped.
    public static func decode(_ data: Data) throws -> Track {
        guard data.count >= headerSize, data.prefix(4).elementsEqual(magic) else {
            throw TrackError.invalid("Not a ride track")
        }
        var reader = Reader(bytes: [UInt8](data), offset: 4)
        let fileVersion = Int(reader.next(UInt16.self))
        guard fileVersion == version else { throw TrackError.unsupportedVersion(fileVersion) }
        let fileRecordSize = Int(reader.next(UInt16.self))
        guard fileRecordSize == recordSize else { throw TrackError.invalid("Record size \(fileRecordSize)") }
        let created = reader.next(Int64.self)
        let count = (data.count - headerSize) / recordSize
        var fixes: [Fix] = []
        fixes.reserveCapacity(count)
        for _ in 0..<count {
            let fix = readFix(&reader)
            if (-maxTimeMillis...maxTimeMillis).contains(fix.timeMillis) { fixes.append(fix) }
        }
        return Track(createdMillis: created, fixes: fixes)
    }

    private static func readFix(_ reader: inout Reader) -> Fix {
        let time = reader.next(Int64.self)
        let latitude = Double(reader.next(Int32.self)) / 1e7
        let longitude = Double(reader.next(Int32.self)) / 1e7
        let altitude = reader.next(Int32.self)
        let speed = readU16(&reader, scale: 100)
        let bearing = readU16(&reader, scale: 100)
        let horizontal = readU16(&reader, scale: 10)
        let vertical = readU16(&reader, scale: 10)
        let flags = reader.next(UInt8.self)
        let satellites = reader.next(UInt8.self)
        let pressure = readU16(&reader, scale: 10)
        return Fix(
            timeMillis: time,
            latitude: latitude,
            longitude: longitude,
            altitudeMeters: altitude == noAltitude ? nil : Double(altitude) / 100,
            altitudeIsMsl: altitude != noAltitude && flags & flagMsl != 0,
            speedMps: speed,
            bearingDegrees: bearing,
            horizontalAccuracyMeters: horizontal,
            verticalAccuracyMeters: vertical,
            satellites: satellites == noU8 ? nil : Int(satellites),
            pressureHpa: pressure
        )
    }

    private static func u16(_ value: Double?, scale: Double) -> UInt16 {
        guard let value, !value.isNaN else { return noU16 }
        return UInt16(min(max(RideRounding.int64(value * scale), 0), Int64(noU16) - 1))
    }

    private static func readU16(_ reader: inout Reader, scale: Double) -> Double? {
        let value = reader.next(UInt16.self)
        return value == noU16 ? nil : Double(value) / scale
    }

    private static func append<Number: FixedWidthInteger>(_ value: Number, to out: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { out.append(contentsOf: $0) }
    }

    /// Reads little-endian numbers one after another; the caller checks the length first.
    private struct Reader {
        let bytes: [UInt8]
        var offset: Int

        mutating func next<Number: FixedWidthInteger>(_ type: Number.Type) -> Number {
            let size = MemoryLayout<Number>.size
            defer { offset += size }
            let raw = bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: Number.self) }
            return Number(littleEndian: raw)
        }
    }
}
