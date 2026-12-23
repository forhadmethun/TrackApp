import AppKit
import XCTest
@testable import TrackApp

@MainActor
final class VisitTests: XCTestCase {
    private var folder: URL!
    private let finder = "com.apple.finder", dock = "com.apple.dock"

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    func testVisitsFollowSwitchesAndIdle() {
        let tracker = UsageTracker(), t = Int(date(23, 9).timeIntervalSince1970)
        tick(tracker, finder, t)
        for second in 1...100 { tick(tracker, finder, t + second) }
        tick(tracker, dock, t + 100)
        tick(tracker, nil, t + 160)
        tick(tracker, dock, t + 500)
        tick(tracker, nil, t + 530)
        XCTAssertEqual(tracker.visits, [
            Visit(app: finder, start: t, end: t + 100),
            Visit(app: dock, start: t + 100, end: t + 160),
            Visit(app: dock, start: t + 500, end: t + 530),
        ])
    }

    func testPausedTimeIsNotAVisit() {
        let tracker = UsageTracker(), t = Int(date(23, 9).timeIntervalSince1970)
        tick(tracker, finder, t)
        tick(tracker, finder, t + 10)
        tick(tracker, finder, t + 60, paused: true)
        tick(tracker, finder, t + 70)
        XCTAssertEqual(tracker.visits, [
            Visit(app: finder, start: t, end: t + 10), Visit(app: finder, start: t + 60, end: t + 70),
        ])
    }

    func testVisitsSurviveRelaunchAndMidnight() {
        let (store, tracker) = launch(date(23, 23)), t = Int(date(23, 23).timeIntervalSince1970)
        tick(tracker, finder, t)
        tick(tracker, finder, t + 60)
        store.flush(tracker)
        XCTAssertEqual(launch(date(23, 23, 30)).1.visits, [Visit(app: finder, start: t, end: t + 60)])
        store.rollOverIfNeeded(tracker, now: date(24, 0))
        XCTAssertEqual(tracker.visits, [])
        store.flush(tracker)
        XCTAssertEqual(store.visits(on: "2026-12-23"), [Visit(app: finder, start: t, end: t + 60)])
        XCTAssertEqual(store.visits(on: "2026-12-24"), [])
    }

    func testResetClearsSavedVisits() {
        let (store, tracker) = launch(date(23, 9)), t = Int(date(23, 9).timeIntervalSince1970)
        tick(tracker, finder, t)
        tick(tracker, finder, t + 60)
        store.flush(tracker)
        tracker.reset()
        store.flush(tracker)
        XCTAssertEqual(launch(date(23, 10)).0.visits(on: "2026-12-23"), [])
    }

    func testDamagedVisitsFileIsKeptAside() throws {
        let visits = folder.appendingPathComponent("visits")
        try FileManager.default.createDirectory(at: visits, withIntermediateDirectories: true)
        try Data("{ broken".utf8).write(to: visits.appendingPathComponent("2026-12-23.json"))
        let (store, tracker) = launch(date(23, 9))
        store.flush(tracker)
        let kept = try FileManager.default.contentsOfDirectory(atPath: visits.path).filter { $0.contains("unreadable") }
        XCTAssertEqual(kept.count, 1)
    }

    func testOnlyTheFrontAppKeepsTimeGoing() {
        let video: [String: Any] = ["AssertType": "PreventUserIdleDisplaySleep", "AssertLevel": 255]
        let download: [String: Any] = ["AssertType": "PreventUserIdleSystemSleep", "AssertLevel": 255]
        let ended: [String: Any] = ["AssertType": "PreventUserIdleDisplaySleep", "AssertLevel": 0]
        XCTAssertTrue(ActivityMonitor.keepsDisplayAwake(pid: 7, assertions: [7: [download, video]]))
        XCTAssertFalse(ActivityMonitor.keepsDisplayAwake(pid: 7, assertions: [7: [download], 8: [video]]))
        XCTAssertFalse(ActivityMonitor.keepsDisplayAwake(pid: 7, assertions: [7: [ended]]))
        XCTAssertFalse(ActivityMonitor.keepsDisplayAwake(pid: 7, assertions: [:]))
    }

    // MARK: Helpers

    private func launch(_ now: Date) -> (DataStore, UsageTracker) {
        let store = DataStore(fileURL: folder.appendingPathComponent("usage.json"), now: now), tracker = UsageTracker()
        store.restoreToday(into: tracker)
        return (store, tracker)
    }

    private func tick(_ tracker: UsageTracker, _ id: String?, _ time: Int, paused: Bool = false) {
        let app = id.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }
        tracker.tick(currentApp: app, paused: paused, now: Date(timeIntervalSince1970: TimeInterval(time)))
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
}
