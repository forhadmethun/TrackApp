import Foundation
import zlib

/// Reads the "SEGB" files in which macOS keeps app usage. Apple doesn't document them, so every length is checked.
enum SegmentFile {
    private static let magic = Array("SEGB".utf8)
    private static let written = 1, empty = 4

    /// The records that are written and undamaged, in order.
    static func records(_ file: Data) -> [Data] {
        let bytes = [UInt8](file)
        if bytes.count >= 56, Array(bytes[52..<56]) == magic { return version1(bytes) }
        if bytes.count >= 32, Array(bytes[0..<4]) == magic { return version2(bytes) }
        return []
    }

    static func crc32(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { UInt32(zlib.crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, uInt($0.count))) }
    }

    private static func version1(_ bytes: [UInt8]) -> [Data] {
        let end = min(Int(uint32(bytes, 0)), bytes.count)
        var records: [Data] = [], position = 56
        while position + 32 <= end {
            let length = int32(bytes, position), start = position + 32
            guard length >= 0, start + length <= end else { break }
            let data = Data(bytes[start..<start + length])
            if int32(bytes, position + 4) == written, uint32(bytes, position + 24) == crc32(data) { records.append(data) }
            position = padded(start + length, to: 8)
        }
        return records
    }

    private static func version2(_ bytes: [UInt8]) -> [Data] {
        let count = int32(bytes, 4), indexStart = bytes.count - 16 * count
        guard count > 0, indexStart >= 32 else { return [] }
        // Entries with the same end describe the same data. The written one comes first.
        let index = (0..<count).map { (end: 32 + int32(bytes, indexStart + 16 * $0), state: int32(bytes, indexStart + 16 * $0 + 4)) }
            .sorted { $0 < $1 }
        var records: [Data] = [], position = 32
        for entry in index where entry.state != empty && entry.end - position >= 8 && entry.end <= indexStart {
            let data = Data(bytes[position + 8..<entry.end])
            if entry.state == written, uint32(bytes, position) == crc32(data) { records.append(data) }
            position = padded(entry.end, to: 4)
        }
        return records
    }

    private static func padded(_ position: Int, to size: Int) -> Int { (position + size - 1) / size * size }

    private static func uint32(_ bytes: [UInt8], _ at: Int) -> UInt32 {
        bytes[at..<at + 4].reversed().reduce(0) { $0 << 8 | UInt32($1) }
    }

    private static func int32(_ bytes: [UInt8], _ at: Int) -> Int { Int(Int32(bitPattern: uint32(bytes, at))) }
}

/// An app came to the front of a phone, or left it.
struct FocusEvent: Equatable {
    let app: String
    /// Seconds since 2001, as macOS writes them.
    let time: Double
    let gained: Bool
}

extension FocusEvent {
    /// Reads a protobuf message. Nil without an app or a possible time.
    init?(_ record: Data) {
        let bytes = [UInt8](record)
        var position = 0, app: String?, time: Double?, gained = false

        func varint() -> UInt64? {
            var value: UInt64 = 0
            for shift in stride(from: 0, to: 70, by: 7) {
                guard position < bytes.count else { return nil }
                let byte = bytes[position]
                position += 1
                value |= UInt64(byte & 0x7F) << UInt64(shift)
                if byte < 0x80 { return value }
            }
            return nil
        }
        func take(_ count: Int) -> ArraySlice<UInt8>? {
            guard count <= bytes.count - position else { return nil }
            defer { position += count }
            return bytes[position..<position + count]
        }

        while position < bytes.count {
            guard let tag = varint() else { return nil }
            switch tag & 7 {
            case 0:
                guard let value = varint() else { return nil }
                if tag >> 3 == 3 { gained = value == 1 }
            case 1:
                guard let value = take(8) else { return nil }
                if tag >> 3 == 4 { time = Double(bitPattern: value.reversed().reduce(0) { $0 << 8 | UInt64($1) }) }
            case 2:
                guard let length = varint().flatMap({ Int(exactly: $0) }), let value = take(length) else { return nil }
                if tag >> 3 == 6 { app = String(bytes: value, encoding: .utf8) }
            case 5:
                guard take(4) != nil else { return nil }
            default: return nil
            }
        }
        // Up to the year 2127. Also leaves out "not a number", which would crash later.
        guard let app, !app.isEmpty, let time, (0..<4e9).contains(time) else { return nil }
        self.init(app: app, time: time, gained: gained)
    }
}
