import AppKit
import XCTest
@testable import TrackApp

@MainActor
final class DataStoreTests: XCTestCase {
    private var folder: URL!
    private var file: URL { folder.appendingPathComponent("usage.json") }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    func testFileFromEarlierVersionKeepsItsTotals() throws {
        try write(#"{"days":{"2026-12-22":{"a":{"appName":"A","seconds":50}},"2026-12-23":{"b":{"appName":"B","seconds":70.5}}}}"#)
        let (store, tracker) = launch(date(23, 10))
        XCTAssertEqual(tracker.usages["b"]?.seconds, 70.5)
        XCTAssertEqual(tracker.usages["b"]?.hours, [:])
        store.flush(tracker)
        XCTAssertEqual(try saved("2026-12-22", "a")?["seconds"] as? Double, 50)
        XCTAssertNil(try saved("2026-12-23", "b")?["hours"])
    }

    func testHoursSurviveRelaunch() throws {
        let (store, tracker) = launch(date(23, 10))
        track(tracker, from: date(23, 9, 50), seconds: 60)
        track(tracker, from: date(23, 10, 5), seconds: 120)
        store.flush(tracker)
        XCTAssertEqual(launch(date(23, 11)).1.usages[finder]?.hours, [9: 60, 10: 120])
        XCTAssertEqual(launch(date(23, 11)).1.usages[finder]?.seconds, 180)
    }

    func testTickCountsInTheHourItStarted() {
        let tracker = launch(date(23, 10)).1
        track(tracker, from: date(23, 9, 59, 59), seconds: 1)
        XCTAssertEqual(tracker.usages[finder]?.hours, [9: 1])
    }

    func testResetSurvivesRelaunch() throws {
        let (store, tracker) = launch(date(23, 10))
        track(tracker, from: date(23, 10), seconds: 60)
        store.flush(tracker)
        tracker.reset()
        store.flush(tracker)
        XCTAssertTrue(launch(date(23, 11)).1.usages.isEmpty)
    }

    func testSleepOverSeveralDaysKeepsUsageOnItsDay() throws {
        let (store, tracker) = launch(date(18, 17))
        track(tracker, from: date(18, 17), seconds: 60)
        store.rollOverIfNeeded(tracker, now: date(21, 9))
        XCTAssertEqual(try saved("2026-12-18", finder)?["seconds"] as? Double, 60)
        XCTAssertNil(try saved("2026-12-20", finder))
        XCTAssertTrue(tracker.usages.isEmpty)
        store.flush(tracker)
        XCTAssertEqual(try saved("2026-12-18", finder)?["seconds"] as? Double, 60)
    }

    func testDateMovingBackLoadsThatDayInsteadOfOverwritingIt() throws {
        try write(#"{"days":{"2026-12-22":{"a":{"appName":"A","seconds":50}}}}"#)
        let (store, tracker) = launch(date(23, 0, 30))
        store.rollOverIfNeeded(tracker, now: date(22, 23, 30))
        store.flush(tracker)
        XCTAssertEqual(try saved("2026-12-22", "a")?["seconds"] as? Double, 50)
    }

    func testDamagedFileIsKeptAside() throws {
        try write("{ broken")
        let (store, tracker) = launch(date(23, 10))
        store.flush(tracker)
        let others = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.contains("unreadable") }
        XCTAssertEqual(others.count, 1)
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent(others[0]), encoding: .utf8), "{ broken")
    }

    // MARK: Helpers

    private let finder = "com.apple.finder"

    private func launch(_ now: Date) -> (DataStore, UsageTracker) {
        let store = DataStore(fileURL: file, now: now), tracker = UsageTracker()
        store.restoreToday(into: tracker)
        return (store, tracker)
    }

    /// One visit to Finder, without counting any time before it.
    private func track(_ tracker: UsageTracker, from start: Date, seconds: TimeInterval) {
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: finder).first
        tracker.tick(currentApp: app, now: start)
        tracker.tick(currentApp: nil, now: start + seconds)
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
    }

    private func write(_ json: String) throws { try Data(json.utf8).write(to: file) }

    private func saved(_ day: String, _ app: String) throws -> [String: Any]? {
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        let days = root?["days"] as? [String: [String: [String: Any]]]
        return days?[day]?[app]
    }
}
