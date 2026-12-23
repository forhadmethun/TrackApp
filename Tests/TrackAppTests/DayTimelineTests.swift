import XCTest
@testable import TrackApp

final class DayTimelineTests: XCTestCase {
    private let visits = [
        Visit(app: "code", start: 0, end: 600),
        Visit(app: "chat", start: 600, end: 610),
        Visit(app: "code", start: 610, end: 1200),
        Visit(app: "web", start: 1200, end: 3000),
        Visit(app: "web", start: 9000, end: 9300),
    ]

    func testRowsAddUpPerAppWithTheLongestFirst() {
        let timeline = make()
        XCTAssertEqual(timeline.rows.map(\.app), ["web", "code", "chat"])
        XCTAssertEqual(timeline.rows.map(\.seconds), [2100, 1190, 10])
        XCTAssertEqual(timeline.rows[1].name, "Code")
        XCTAssertEqual(timeline.rows[2].name, "chat")
        XCTAssertEqual(timeline.rows[0].visits.count, 2)
        XCTAssertEqual([timeline.start, timeline.end], [0, 9300])
    }

    func testListHidesShortVisitsAndJoinsWhatTheySplit() {
        let list = make().list(hidingUnder: 60)
        XCTAssertEqual(list.map(\.app), ["code", "web", "web"])
        XCTAssertEqual(list[0], Visit(app: "code", start: 0, end: 1200))
        XCTAssertEqual(make().list(hidingUnder: 0), visits)
    }

    func testLongerBreaksStaySeparate() {
        XCTAssertEqual(make().list(hidingUnder: 60).suffix(2).map(\.start), [1200, 9000])
    }

    func testDevicesStaySeparateAtTheSameTime() {
        let timeline = DayTimeline(visits: [
            Visit(app: "code", start: 0, end: 100), Visit(app: "code", start: 100, end: 900),
            Visit(app: "code", start: 50, end: 500, device: "Work"), Visit(app: "code", start: 500, end: 600, device: "Work"),
        ], names: [:]) { _ in .coding }
        XCTAssertEqual(timeline.visits.map(\.device), [nil, "Work"])
        XCTAssertEqual(timeline.rows.map(\.seconds), [900, 550])
        XCTAssertEqual(timeline.end, 900)
    }

    func testVisitAtATime() {
        XCTAssertEqual(make().rows[0].visit(at: 1300, tolerance: 0)?.start, 1200)
        XCTAssertNil(make().rows[0].visit(at: 4000, tolerance: 10))
        XCTAssertEqual(make().rows[2].visit(at: 620, tolerance: 15)?.start, 600)
    }

    func testEmptyDay() {
        XCTAssertTrue(DayTimeline(visits: [], names: [:]) { _ in .other }.rows.isEmpty)
    }

    private func make() -> DayTimeline {
        DayTimeline(visits: visits, names: ["code": "Code", "web": "Web"]) { _ in .other }
    }
}
