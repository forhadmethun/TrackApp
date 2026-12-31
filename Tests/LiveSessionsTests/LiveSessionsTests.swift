import XCTest
@testable import LiveSessions

final class LiveSessionsTests: XCTestCase {
    private func opened(_ app: String, _ time: Double) -> AppEvent { AppEvent(app: app, time: time) }
    private func closed(_ time: Double) -> AppEvent { AppEvent(app: nil, time: time) }

    private func summary(_ events: [AppEvent], now: Double = 100_000) -> [String] {
        sessions(events, now: now).map { "\($0.app) \(Int($0.start))-\(Int($0.end))\($0.isOpen ? " open" : "")" }
    }

    func testOpenThenClose() {
        XCTAssertEqual(summary([opened("A", 0), closed(4000)]), ["A 0-1800"])
    }

    func testOpeningAnotherAppEndsTheFirst() {
        XCTAssertEqual(summary([opened("A", 0), opened("B", 100), closed(200)]), ["A 0-100", "B 100-200"])
    }

    func testCloseRightAfterAnOpeningBelongsToTheAppBefore() {
        XCTAssertEqual(summary([opened("A", 0), opened("B", 100), closed(101), closed(200)]), ["A 0-100", "B 100-200"])
    }

    func testOnlyOneCloseBelongsToTheAppBefore() {
        XCTAssertEqual(summary([opened("A", 0), opened("B", 100), closed(100.5), closed(101.5)]), ["A 0-100", "B 100-101"])
    }

    func testQuickCloseWithoutAnAppBeforeIsReal() {
        XCTAssertEqual(summary([opened("A", 0), closed(50), opened("B", 100), closed(101)]), ["A 0-50", "B 100-101"])
    }

    func testMissingCloseCountsAtMost30Minutes() {
        XCTAssertEqual(summary([opened("A", 0), opened("B", 9000), closed(9100)]), ["A 0-1800", "B 9000-9100"])
    }

    func testOpenSessionCountsAtMost30Minutes() {
        XCTAssertEqual(summary([opened("A", 0)], now: 60), ["A 0-60 open"])
        XCTAssertEqual(summary([opened("A", 0)], now: 9000), ["A 0-1800 open"])
    }

    /// Opened 40 minutes before midnight, locked 19 minutes later, unlocked for a moment after 2 a.m.
    private func lockedOvernight(awake: (Double, Double)?) -> (length: Double, nextDay: Double) {
        let midnight = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000)).timeIntervalSince1970
        let events = [AppEvent(app: "A", time: midnight - 2400, awake: awake?.0),
                      AppEvent(app: nil, time: midnight + 7322, awake: awake?.1)]
        let visit = sessions(events, now: midnight + 8000)[0]
        return (visit.end - visit.start, todaySeconds(events, app: "A", now: midnight + 8000))
    }

    func testTimeAsleepDoesNotCount() {
        let visit = lockedOvernight(awake: (1000, 2142))
        XCTAssertEqual(visit.length, 1142)
        XCTAssertEqual(visit.nextDay, 0)
    }

    func testALateCloseCountsAtMost30Minutes() {
        let visit = lockedOvernight(awake: nil)
        XCTAssertEqual(visit.length, 1800)
        XCTAssertEqual(visit.nextDay, 0)
    }

    func testAwakeTimeIsIgnoredAfterARestart() {
        XCTAssertEqual(lockedOvernight(awake: (1000, 50)).length, 1800)
    }

    func testEventsSavedWithoutAwakeStillDecode() throws {
        let data = Data(#"[{"app":"A","time":5}]"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode([AppEvent].self, from: data), [opened("A", 5)])
    }

    func testSameAppOpenedTwice() {
        XCTAssertEqual(summary([opened("A", 0), opened("A", 100), closed(200)]), ["A 0-100", "A 100-200"])
    }

    func testEventsOutOfOrder() {
        XCTAssertEqual(summary([closed(200), opened("B", 100), opened("A", 0)]), ["A 0-100", "B 100-200"])
    }

    func testCloseWithoutAnOpening() {
        XCTAssertEqual(summary([closed(10), closed(20)]), [])
    }

    func testTodayStartsAtMidnight() {
        let midnight = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000)).timeIntervalSince1970
        let events = [opened("A", midnight - 300), closed(midnight + 120), opened("B", midnight + 200), closed(midnight + 260),
                      opened("A", midnight + 300), closed(midnight + 330)]
        XCTAssertEqual(todaySeconds(events, app: "A", now: midnight + 1000), 150)
    }

    func testText() {
        XCTAssertEqual(todayText(app: "A", seconds: 59), "A: 0m today on this iPhone")
        XCTAssertEqual(todayText(app: "A", seconds: 48 * 60 + 5), "A: 48m today on this iPhone")
        XCTAssertEqual(todayText(app: "A", seconds: 3780), "A: 1h 03m today on this iPhone")
    }

    func testOldEventsAreForgotten() {
        let day = 86_400.0
        XCTAssertEqual(adding(closed(10 * day), to: [opened("A", 0), opened("B", 9 * day)]), [opened("B", 9 * day), closed(10 * day)])
    }

    private let noon = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000)).timeIntervalSince1970 + 43_200

    func testBannersRepeatWithTheTotalOfToday() {
        let events = [opened("A", noon), closed(noon + 600), opened("A", noon + 1000)]
        let banners = laterBanners(events, now: noon + 1000)
        XCTAssertEqual(banners.prefix(2), [LaterBanner(after: 300, text: "A: 15m today on this iPhone"),
                                           LaterBanner(after: 600, text: "A: 20m today on this iPhone")])
        XCTAssertEqual(banners.last, LaterBanner(after: 1800, text: "A: 40m today on this iPhone"))
    }

    func testNoBannersAfterAClose() {
        XCTAssertEqual(laterBanners([opened("A", noon), closed(noon + 60)], now: noon + 60), [])
    }

    func testLateCloseKeepsTheBannersOfTheNewApp() {
        let banners = laterBanners([opened("A", noon), opened("B", noon + 100), closed(noon + 101)], now: noon + 101)
        XCTAssertEqual(banners.first, LaterBanner(after: 299, text: "B: 5m today on this iPhone"))
    }

    /// Nothing can stop them while the iPhone is locked.
    func testBannersStopAfter30Minutes() {
        XCTAssertEqual(laterBanners([opened("A", noon)], now: noon).last?.after, 1800)
    }
}
