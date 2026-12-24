import XCTest
@testable import TrackApp

/// Builds the files in which macOS keeps app usage. All content is made up.
enum FakeSegment {
    struct Entry { var data: Data, state: Int32 = 1, breaksCRC = false }

    static func bytes<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
    static func bytes(_ value: Double) -> Data { bytes(value.bitPattern) }

    static func version1(_ entries: [Entry]) -> Data {
        var body = Data()
        for entry in entries {
            body += bytes(Int32(entry.data.count)) + bytes(entry.state) + bytes(1.0) + bytes(1.0)
            body += bytes(crc(entry)) + bytes(Int32(0)) + entry.data
            while (56 + body.count) % 8 != 0 { body.append(0) }
        }
        return bytes(UInt32(56 + body.count)) + Data(count: 48) + Data("SEGB".utf8) + body
    }

    /// `repeated` lists entries that appear twice in the index.
    static func version2(_ entries: [Entry], repeated: Set<Int> = []) -> Data {
        var body = Data(), index: [Data] = []
        for (number, entry) in entries.enumerated() {
            body += bytes(crc(entry)) + bytes(Int32(0)) + entry.data
            let row = bytes(Int32(body.count)) + bytes(entry.state) + bytes(1.0)
            index += repeated.contains(number) ? [row, row] : [row]
            while body.count % 4 != 0 { body.append(0) }
        }
        // The index is not in order.
        return Data("SEGB".utf8) + bytes(Int32(index.count)) + Data(count: 24) + body + index.reversed().reduce(Data(), +)
    }

    /// One event as macOS writes it, with fields TrackApp doesn't know.
    static func event(_ app: String?, _ time: Double?, gained: Bool) -> Data {
        var data = Data([0x08, 0x96, 0x01, 0x12, 0x02, 0x68, 0x69, 0x18, gained ? 1 : 0])
        if let time { data += Data([0x21]) + bytes(time) }
        data += Data([0x2D, 1, 2, 3, 4])
        if let app { data += Data([0x32, UInt8(app.utf8.count)]) + Data(app.utf8) }
        return data
    }

    private static func crc(_ entry: Entry) -> UInt32 { SegmentFile.crc32(entry.data) &+ (entry.breaksCRC ? 1 : 0) }
}

final class SegmentFileTests: XCTestCase {
    private let texts = ["one", "three", "a longer record", "x"].map { Data($0.utf8) }
    private var entries: [FakeSegment.Entry] { texts.map { .init(data: $0) } }

    func testCRCIsZlibs() { XCTAssertEqual(SegmentFile.crc32(Data("123456789".utf8)), 0xCBF4_3926) }

    func testBothVersionsReturnRecordsInOrder() {
        XCTAssertEqual(SegmentFile.records(FakeSegment.version1(entries)), texts)
        XCTAssertEqual(SegmentFile.records(FakeSegment.version2(entries)), texts)
    }

    func testSkipsDeletedEmptyAndDamagedRecords() {
        var entries = entries
        entries[0].state = 3
        entries[2].breaksCRC = true
        XCTAssertEqual(SegmentFile.records(FakeSegment.version1(entries)), [texts[1], texts[3]])
        XCTAssertEqual(SegmentFile.records(FakeSegment.version2(entries)), [texts[1], texts[3]])
        // Empty ones have no data in version 2, so they come last here.
        entries.append(.init(data: Data(), state: 4))
        XCTAssertEqual(SegmentFile.records(FakeSegment.version1(entries)), [texts[1], texts[3]])
        XCTAssertEqual(SegmentFile.records(FakeSegment.version2(entries)), [texts[1], texts[3]])
    }

    func testTwoIndexEntriesWithTheSameEndAreOneRecord() {
        XCTAssertEqual(SegmentFile.records(FakeSegment.version2(entries, repeated: [1, 3])), texts)
    }

    func testCutOffAndChangedFilesDontCrash() {
        for file in [FakeSegment.version1(entries), FakeSegment.version2(entries)] {
            for length in 0...file.count {
                XCTAssertTrue(Set(SegmentFile.records(file.prefix(length))).isSubset(of: texts))
            }
            for index in file.indices {
                for value: UInt8 in [0x00, 0x7F, 0x80, 0xFF] {
                    var changed = file
                    changed[index] = value
                    XCTAssertTrue(Set(SegmentFile.records(changed)).isSubset(of: texts))
                }
            }
        }
    }

    func testReadsAnEvent() {
        XCTAssertEqual(FocusEvent(FakeSegment.event("a.b", 12.5, gained: true)), FocusEvent(app: "a.b", time: 12.5, gained: true))
        XCTAssertEqual(FocusEvent(FakeSegment.event("a.b", 12.5, gained: false)), FocusEvent(app: "a.b", time: 12.5, gained: false))
        XCTAssertNil(FocusEvent(FakeSegment.event(nil, 12.5, gained: true)))
        XCTAssertNil(FocusEvent(FakeSegment.event("a.b", nil, gained: true)))
        XCTAssertNil(FocusEvent(Data()))
    }

    func testImpossibleTimesAreNoEvent() {
        for time in [Double.nan, .infinity, -.infinity, -1, 1e300] {
            XCTAssertNil(FocusEvent(FakeSegment.event("a.b", time, gained: true)))
        }
    }

    func testDamagedEventsDontCrash() {
        let event = FakeSegment.event("a.b", 12.5, gained: true)
        for length in 0...event.count { _ = FocusEvent(event.prefix(length)) }
        for index in event.indices {
            for value in UInt8.min...UInt8.max {
                var changed = event
                changed[index] = value
                _ = FocusEvent(changed)
            }
        }
        // A length of 2^63 and one that never ends.
        _ = FocusEvent(Data([0x32] + Array(repeating: 0x80, count: 9) + [0x01]))
        _ = FocusEvent(Data([0x32] + Array(repeating: 0xFF, count: 40)))
    }
}
