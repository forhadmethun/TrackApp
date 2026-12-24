import XCTest
@testable import TrackApp

/// The mobile app checks the same file, so both always show the same numbers.
@MainActor
final class SharedFixtureTests: XCTestCase {
    private struct Fixture: Decodable {
        let timeZone: String, day: String, days: [DeviceDay], appSeconds: [String: TimeInterval], screenSeconds: TimeInterval
    }

    func testTotalsMatchTheMobileApp() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../Fixtures/device-days.json")
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: file))
        setenv("TZ", fixture.timeZone, 1)
        NSTimeZone.resetSystemTimeZone()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            unsetenv("TZ")
            NSTimeZone.resetSystemTimeZone()
            try? FileManager.default.removeItem(at: folder)
        }
        let others = OtherDevices(folder: folder.appendingPathComponent("devices"))
        for (index, day) in fixture.days.enumerated() { others.save(day, fixture.day, of: "\(index)") }
        let usage = DeviceUsage(store: DataStore(fileURL: folder.appendingPathComponent("usage.json")), others: others)
        XCTAssertEqual(usage.records(on: fixture.day).mapValues(\.seconds), fixture.appSeconds)
        XCTAssertEqual(usage.screenSeconds(on: fixture.day), fixture.screenSeconds)
        for app in fixture.days.flatMap({ day in day.apps.map { (day, $0) } }) {
            let visits = app.0.visits.filter { $0.app == app.1.key }
            XCTAssertEqual(visits.reduce(into: [:]) { $0.merge($1.hours, uniquingKeysWith: +) }, app.1.value.hours)
        }
    }
}
