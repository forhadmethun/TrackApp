import XCTest
@testable import TrackApp

final class HourlyDigestTests: XCTestCase {
    func testDueOnceAtTheTopOfTheHour() {
        var digest = HourlyDigest(now: at(9, 30))
        XCTAssertFalse(digest.isDue(now: at(9, 59, 59)))
        XCTAssertTrue(digest.isDue(now: at(10, 0)))
        XCTAssertFalse(digest.isDue(now: at(10, 0, 30)))
        XCTAssertTrue(digest.isDue(now: at(11, 0)))
    }

    func testNotDueWhenLaunchedInMinuteZero() {
        var digest = HourlyDigest(now: at(9, 0, 10))
        XCTAssertFalse(digest.isDue(now: at(9, 0, 11)))
    }

    func testNoLateDigestAfterWaking() {
        var digest = HourlyDigest(now: at(7, 30))
        XCTAssertFalse(digest.isDue(now: at(9, 12)))
        XCTAssertTrue(digest.isDue(now: at(10, 0)))
    }

    private func at(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: hour, minute: minute, second: second))!
    }
}
