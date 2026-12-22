import AppKit
import XCTest
@testable import TrackApp

@MainActor
final class SessionTimerTests: XCTestCase {
    func testSessionRestartsOnAppSwitchWhileTotalKeepsCounting() throws {
        let a = try app("com.apple.finder"), b = try app("com.apple.dock")
        let tracker = UsageTracker(), start = Date()
        func tick(_ app: NSRunningApplication?, at s: TimeInterval) { tracker.tick(currentApp: app, now: start + s) }

        tick(a, at: 0)
        let base = tracker.currentUsage!.seconds
        tick(a, at: 300)
        XCTAssertEqual(tracker.sessionSeconds, 300, accuracy: 0.01)

        tick(b, at: 300)
        tick(b, at: 1200)
        XCTAssertEqual(tracker.sessionSeconds, 900, accuracy: 0.01)

        tick(a, at: 1200)
        XCTAssertEqual(tracker.sessionSeconds, 0, accuracy: 0.01)
        tick(a, at: 1260)
        XCTAssertEqual(tracker.sessionSeconds, 60, accuracy: 0.01)
        XCTAssertEqual(tracker.currentUsage!.seconds - base, 360, accuracy: 0.01)
    }

    func testIdlePausesSessionWithoutRestartingIt() throws {
        let a = try app("com.apple.finder")
        let tracker = UsageTracker(), start = Date()
        tracker.tick(currentApp: a, now: start)
        tracker.tick(currentApp: nil, now: start + 100)
        tracker.tick(currentApp: a, now: start + 500)
        tracker.tick(currentApp: a, now: start + 520)
        XCTAssertEqual(tracker.sessionSeconds, 120, accuracy: 0.01)
    }

    private func app(_ id: String) throws -> NSRunningApplication {
        try XCTUnwrap(NSRunningApplication.runningApplications(withBundleIdentifier: id).first)
    }
}
