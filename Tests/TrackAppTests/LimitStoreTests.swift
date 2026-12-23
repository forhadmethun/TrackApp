import XCTest
@testable import TrackApp

@MainActor
final class LimitStoreTests: XCTestCase {
    private let suite = UUID().uuidString
    private lazy var defaults = UserDefaults(suiteName: suite)!

    override func tearDown() async throws { UserDefaults().removePersistentDomain(forName: suite) }

    func testNothingIsOverWithoutALimit() {
        let store = LimitStore(defaults: defaults)
        XCTAssertNil(store.passedLimit(usage(100_000)))
        XCTAssertFalse(store.shouldNotify(usage(100_000), day: "2026-12-23"))
    }

    func testOverFromTheLimitOn() {
        let store = LimitStore(defaults: defaults)
        store.limits["a"] = 15
        XCTAssertNil(store.passedLimit(usage(899)))
        XCTAssertEqual(store.passedLimit(usage(900)), 900)
    }

    func testOneNotificationADayAlsoAfterRelaunch() {
        let store = LimitStore(defaults: defaults)
        store.limits["a"] = 15
        XCTAssertFalse(store.shouldNotify(usage(899), day: "2026-12-23"))
        XCTAssertTrue(store.shouldNotify(usage(900), day: "2026-12-23"))
        XCTAssertFalse(store.shouldNotify(usage(901), day: "2026-12-23"))
        let next = LimitStore(defaults: defaults)
        XCTAssertFalse(next.shouldNotify(usage(950), day: "2026-12-23"))
        XCTAssertTrue(next.shouldNotify(usage(900), day: "2026-12-24"))
    }

    func testLimitsAndGoalsSurviveRelaunchAndCanBeTurnedOff() {
        let store = LimitStore(defaults: defaults)
        store.limits["a"] = 30
        store.goals["coding"] = 240
        let next = LimitStore(defaults: defaults)
        XCTAssertEqual(next.limits, ["a": 30])
        XCTAssertEqual(next.goals, ["coding": 240])
        next.limits["a"] = nil
        XCTAssertEqual(LimitStore(defaults: defaults).limits, [:])
    }

    private func usage(_ seconds: TimeInterval) -> UsageTracker.AppUsage {
        UsageTracker.AppUsage(id: "a", name: "A", icon: nil, seconds: seconds)
    }
}
