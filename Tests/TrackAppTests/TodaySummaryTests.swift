import XCTest
@testable import TrackApp

@MainActor
final class TodaySummaryTests: XCTestCase {
    func testDifferenceFromYesterday() {
        XCTAssertEqual(TodaySummary.difference(today: 3600, yesterday: 5400), "30m less than all of yesterday")
        XCTAssertEqual(TodaySummary.difference(today: 9000, yesterday: 5400), "1h 00m more than all of yesterday")
        XCTAssertEqual(TodaySummary.difference(today: 5430, yesterday: 5400), "Same as yesterday")
        XCTAssertNil(TodaySummary.difference(today: 3600, yesterday: 0))
    }

    func testHoursAddUpAllAppsAndRunFromTheFirstUsedHourToNow() {
        let hours = TodaySummary.hours([[7: 60, 9: 100], [9: 50]], now: 16)
        XCTAssertEqual(hours.map(\.hour), Array(7...16))
        XCTAssertEqual(hours.map(\.seconds), [60, 0, 150, 0, 0, 0, 0, 0, 0, 0])
    }

    func testShortDayStillShowsEightHours() {
        XCTAssertEqual(TodaySummary.hours([[16: 60]], now: 16).map(\.hour), Array(9...16))
        XCTAssertEqual(TodaySummary.hours([], now: 2).map(\.hour), Array(0...7))
    }

    func testGoalCountsOnlyAppsInTheCategory() {
        let usages = ["code", "term", "chat"].map { UsageTracker.AppUsage(id: $0, name: $0, icon: nil, seconds: 100) }
        let seconds = TodaySummary.seconds(in: .coding, usages) { $0 == "chat" ? .communication : .coding }
        XCTAssertEqual(seconds, 200)
    }
}
