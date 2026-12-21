// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

public enum RideExportError: Error, Equatable, Sendable {

    /// The archive would pass what a ZIP file holds: 4 GB or 65 535 files.
    case archiveTooLarge
}

/// Writes a ZIP archive to a file, one entry at a time, without compression.
final class ZipFileWriter {

    private let handle: FileHandle
    private let dosTime: UInt16
    private let dosDate: UInt16
    private var directory = Data()
    private var offset = 0
    private var count = 0

    /// Replaces the file at `url`. Every entry is dated `modified`, in `timeZone`.
    init(url: URL, modified: Date, timeZone: TimeZone) throws {
        try Data().write(to: url)
        handle = try FileHandle(forWritingTo: url)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: modified)
        func part(_ value: Int?, _ fallback: Int) -> UInt16 { UInt16(value ?? fallback) }
        let year = part(min(max(parts.year ?? 1980, 1980), 2107) - 1980, 0)
        dosDate = (year << 9) | (part(parts.month, 1) << 5) | part(parts.day, 1)
        dosTime = (part(parts.hour, 0) << 11) | (part(parts.minute, 0) << 5) | (part(parts.second, 0) / 2)
    }

    deinit {
        try? handle.close()
    }

    func add(name: String, contents: Data) throws {
        let nameBytes = Data(name.utf8)
        guard offset + contents.count + directory.count + 1_024 < Int(UInt32.max),
              nameBytes.count < Int(UInt16.max), count < Int(UInt16.max) - 1 else {
            throw RideExportError.archiveTooLarge
        }
        // What both headers of an entry share: version 2.0, UTF-8 name, stored.
        var shared = Data()
        shared.append(littleEndian: UInt16(20))
        shared.append(littleEndian: UInt16(0x0800))
        shared.append(littleEndian: UInt16(0))
        shared.append(littleEndian: dosTime)
        shared.append(littleEndian: dosDate)
        shared.append(littleEndian: Crc32.of(contents))
        shared.append(littleEndian: UInt32(contents.count))
        shared.append(littleEndian: UInt32(contents.count))
        shared.append(littleEndian: UInt16(nameBytes.count))
        shared.append(littleEndian: UInt16(0))

        var local = Data()
        local.append(littleEndian: UInt32(0x0403_4b50))
        local.append(shared)
        local.append(nameBytes)
        try handle.write(contentsOf: local)
        try handle.write(contentsOf: contents)

        directory.append(littleEndian: UInt32(0x0201_4b50))
        directory.append(littleEndian: UInt16(20))
        directory.append(shared)
        directory.append(Data(count: 10))
        directory.append(littleEndian: UInt32(offset))
        directory.append(nameBytes)

        offset += local.count + contents.count
        count += 1
    }

    /// Writes the central directory and closes the file.
    func finish() throws {
        var end = directory
        end.append(littleEndian: UInt32(0x0605_4b50))
        end.append(littleEndian: UInt32(0))
        end.append(littleEndian: UInt16(count))
        end.append(littleEndian: UInt16(count))
        end.append(littleEndian: UInt32(directory.count))
        end.append(littleEndian: UInt32(offset))
        end.append(littleEndian: UInt16(0))
        try handle.write(contentsOf: end)
        try handle.close()
    }
}

/// The CRC-32 a ZIP entry carries.
enum Crc32 {

    private static let table: [UInt32] = (0..<256).map { byte in
        (0..<8).reduce(UInt32(byte)) { value, _ in value & 1 != 0 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
    }

    static func of(_ data: Data) -> UInt32 {
        ~data.reduce(UInt32.max) { crc, byte in table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
    }
}

extension Data {
    fileprivate mutating func append<Number: FixedWidthInteger>(littleEndian value: Number) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
