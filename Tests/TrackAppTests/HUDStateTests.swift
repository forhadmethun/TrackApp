import XCTest
@testable import TrackApp

@MainActor
final class HUDStateTests: XCTestCase {
    func testSettingsAndSpotSurviveRelaunch() {
        let name = UUID().uuidString, defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let state = HUDState(defaults: defaults)
        XCTAssertEqual(state.settings, TimerSettings())
        XCTAssertEqual(state.placement, .standard)
        state.settings.size = 40
        state.settings.font = .mono
        state.placement = HUDPlacement(x: 0, y: 1)
        let next = HUDState(defaults: defaults)
        XCTAssertEqual(next.settings, state.settings)
        XCTAssertEqual(next.placement, HUDPlacement(x: 0, y: 1))
    }

    func testMinimizeOnlyShrinksTheFullLayout() {
        let name = UUID().uuidString, state = HUDState(defaults: UserDefaults(suiteName: name)!)
        defer { UserDefaults().removePersistentDomain(forName: name) }
        state.isCollapsed = true
        XCTAssertEqual(state.layout, .compact)
        state.settings.layout = .timeOnly
        XCTAssertEqual(state.layout, .timeOnly)
    }

    func testClockText() {
        XCTAssertEqual(TimeText.clock(5047, seconds: true), "1:24:07")
        XCTAssertEqual(TimeText.clock(312, seconds: true), "05:12")
        XCTAssertEqual(TimeText.clock(5047, seconds: false), "1h 24m")
        XCTAssertEqual(TimeText.clock(312, seconds: false), "5m")
    }
}
