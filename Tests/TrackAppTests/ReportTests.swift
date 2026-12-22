import XCTest
@testable import TrackApp

final class ReportTests: XCTestCase {
    private let days: [String: [String: UsageRecord]] = [
        "2026-12-20": ["code": UsageRecord(appName: "Code", seconds: 5000, hours: nil)],
        "2026-12-21": [
            "code": UsageRecord(appName: "Code", seconds: 3600, hours: [9: 1800, 17: 1800]),
            "chat": UsageRecord(appName: "Chat", seconds: 600, hours: [9: 600]),
        ],
        "2026-12-23": ["code": UsageRecord(appName: "Code 2", seconds: 1200, hours: [10: 1200])],
    ]

    func testRangeIncludesBothEndsAndNothingElse() {
        let report = make(21, 23)
        XCTAssertEqual(report.total, 5400)
        XCTAssertEqual(report.apps.map(\.id), ["code", "chat"])
        XCTAssertEqual(report.apps.map(\.seconds), [4800, 600])
        XCTAssertEqual(report.apps[0].name, "Code 2")
        XCTAssertEqual(report.incompleteDays, 0)
    }

    func testAverageCountsOnlyDaysWithUsage() {
        XCTAssertEqual(make(21, 23).average, 2700)
        XCTAssertEqual(make(22, 22).average, 0)
    }

    func testTimeOfDayStopsBeforeTheEndHour() {
        let report = make(21, 23, hours: 9..<17)
        XCTAssertEqual(report.total, 1800 + 600 + 1200)
        XCTAssertEqual(report.apps.first { $0.id == "code" }?.seconds, 3000)
    }

    func testDaysWithoutHoursAreLeftOutOfATimeFilterAndCounted() {
        XCTAssertEqual(make(20, 23).total, 10400)
        XCTAssertEqual(make(20, 23).incompleteDays, 0)
        let filtered = make(20, 23, hours: 9..<17)
        XCTAssertEqual(filtered.total, 3600)
        XCTAssertEqual(filtered.incompleteDays, 1)
    }

    func testSingleDayWithoutHoursKeepsItsTotalAndSaysSo() {
        let report = make(20, 20)
        XCTAssertEqual(report.total, 5000)
        XCTAssertTrue(report.bars.allSatisfy { $0.seconds.isEmpty })
        XCTAssertEqual(report.incompleteDays, 1)
        XCTAssertNil(report.busiestHour)
    }

    func testBarsArePerDayOrPerHourForOneDay() {
        let range = make(20, 23)
        XCTAssertEqual(range.bars.map(\.id), ["2026-12-20", "2026-12-21", "2026-12-22", "2026-12-23"])
        XCTAssertEqual(range.bars[1].seconds, [.coding: 3600, .communication: 600])
        let day = make(21, 21, hours: 9..<18)
        XCTAssertEqual(day.bars.count, 9)
        XCTAssertEqual(day.bars[0].seconds, [.coding: 1800, .communication: 600])
        XCTAssertEqual(day.bars[8].total, 1800)
    }

    func testBusiestHour() {
        XCTAssertEqual(make(21, 23).busiestHour, 9)
        XCTAssertEqual(make(21, 23, hours: 10..<24).busiestHour, 17)
    }

    func testPresets() {
        let today = date(23)
        XCTAssertEqual(ReportFilter.Preset.today.days(today: today), date(23)...date(23))
        XCTAssertEqual(ReportFilter.Preset.yesterday.days(today: today), date(22)...date(22))
        XCTAssertEqual(ReportFilter.Preset.last7Days.days(today: today), date(17)...date(23))
        XCTAssertEqual(ReportFilter.Preset.last30Days.days(today: today), date(24, month: 11)...date(23))
    }

    private func make(_ from: Int, _ to: Int, hours: Range<Int> = 0..<24) -> Report {
        Report(days: days, filter: ReportFilter(days: date(from)...date(to), hours: hours)) {
            $0 == "code" ? .coding : .communication
        }
    }

    private func date(_ day: Int, month: Int = 12) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: month, day: day))!
    }
}
