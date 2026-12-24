import XCTest
@testable import TrackApp

final class PhoneVisitsTests: XCTestCase {
    private let zero = 978_307_200

    func testGainAndLossMakeAVisit() {
        XCTAssertEqual(visits(gain("a", 0), lose("a", 60)), [visit("a", 0, 60)])
    }

    func testTheNextAppEndsTheOneBefore() {
        XCTAssertEqual(visits(gain("a", 0), gain("b", 30), lose("b", 40)), [visit("a", 0, 30), visit("b", 30, 40)])
    }

    func testASecondGainKeepsTheFirstStart() {
        XCTAssertEqual(visits(gain("a", 0), gain("a", 20), lose("a", 60)), [visit("a", 0, 60)])
    }

    func testAnOpenAppIsNoVisitYet() {
        XCTAssertEqual(visits(gain("a", 0)), [])
    }

    func testLosingAnotherAppChangesNothing() {
        XCTAssertEqual(visits(gain("a", 0), lose("b", 10), lose("a", 60)), [visit("a", 0, 60)])
    }

    func testTheHomeScreenEndsAnAppButDoesNotCount() {
        XCTAssertEqual(visits(gain("a", 0), gain("com.apple.SpringBoard", 30), lose("com.apple.SpringBoard", 90)), [visit("a", 0, 30)])
    }

    func testSystemScreensDoNotCount() {
        for app in ["com.apple.SleepLockScreen", "com.apple.control-center", "com.apple.springboard.today-view"] {
            XCTAssertEqual(visits(gain("a", 0), gain(app, 30), lose(app, 90)), [visit("a", 0, 30)])
            XCTAssertEqual(PhoneVisits.cleaned([visit(app, 0, 60), visit("a", 60, 90)]), [visit("a", 60, 90)])
        }
    }

    func testAVisitOfManyHoursNeedsItsOwnEnd() {
        let night = 4.0 * 3600
        // The phone was switched off while the app was open.
        XCTAssertEqual(visits(gain("a", 0), gain("b", night), lose("b", night + 10)), [visit("b", Int(night), Int(night) + 10)])
        XCTAssertEqual(visits(gain("a", 0), lose("a", night)), [visit("a", 0, Int(night))])
        XCTAssertEqual(visits(gain("a", 0), gain("b", 3600)), [visit("a", 0, 3600)])
    }

    func testVisitsUnderASecondAreSkipped() {
        XCTAssertEqual(visits(gain("a", 0.1), lose("a", 0.9)), [])
    }

    func testAVisitOverMidnightIsSplit() {
        let midnight = Int(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 24))!.timeIntervalSince1970)
        let days = PhoneVisits.byDay([Visit(app: "a", start: midnight - 60, end: midnight + 30)])
        XCTAssertEqual(days, ["2026-12-23": [Visit(app: "a", start: midnight - 60, end: midnight)],
                              "2026-12-24": [Visit(app: "a", start: midnight, end: midnight + 30)]])
    }

    func testUnion() {
        let a = [visit("a", 0, 60), visit("b", 60, 90)]
        XCTAssertEqual(PhoneVisits.union(a, a), a)
        XCTAssertEqual(PhoneVisits.union(a, []), a)
        XCTAssertEqual(PhoneVisits.union([visit("a", 0, 60)], [visit("a", 20, 60)]), [visit("a", 0, 60)])
        XCTAssertEqual(PhoneVisits.union([visit("a", 0, 40)], [visit("a", 20, 60)]), [visit("a", 0, 60)])
        XCTAssertEqual(PhoneVisits.union([visit("a", 60, 90)], [visit("a", 0, 60)]), [visit("a", 0, 60), visit("a", 60, 90)])
        XCTAssertEqual(PhoneVisits.union([visit("a", 0, 60)], [visit("b", 20, 40)]), [visit("a", 0, 60), visit("b", 20, 40)])
    }

    func testWithoutLeavesOutCoveredTime() {
        let long = [visit("a", 0, 100)]
        XCTAssertEqual(PhoneVisits.without(long, [visit("a", 0, 100)]), [])
        XCTAssertEqual(PhoneVisits.without(long, [visit("b", 0, 100)]), long)
        XCTAssertEqual(PhoneVisits.without(long, [visit("a", 20, 30), visit("a", 90, 200)]), [visit("a", 0, 20), visit("a", 30, 90)])
    }

    func testMacIDs() {
        XCTAssertEqual(PhoneVisits.macID("com.google.chrome.ios"), "com.google.Chrome")
        XCTAssertEqual(PhoneVisits.macID("com.apple.InCallService"), "com.apple.mobilephone")
        XCTAssertEqual(PhoneVisits.macID("com.example.app"), "com.example.app")
    }

    private func gain(_ app: String, _ time: Double) -> FocusEvent { FocusEvent(app: app, time: time, gained: true) }
    private func lose(_ app: String, _ time: Double) -> FocusEvent { FocusEvent(app: app, time: time, gained: false) }
    private func visit(_ app: String, _ start: Int, _ end: Int) -> Visit { Visit(app: app, start: zero + start, end: zero + end) }
    private func visits(_ events: FocusEvent...) -> [Visit] { PhoneVisits.visits(events) }
}
