import XCTest
@testable import TrackApp

final class HUDPlacementTests: XCTestCase {
    private let window = NSRect(x: 100, y: 50, width: 1000, height: 700)
    private let expanded = NSSize(width: 280, height: 44)
    private let collapsed = NSSize(width: 110, height: 36)

    func testDefaultSpotKeepsRightEdgeWhenCollapsed() {
        let spot = HUDPlacement.standard
        XCTAssertEqual(spot.frame(size: expanded, in: window).maxX, 1088, accuracy: 0.01)
        XCTAssertEqual(spot.frame(size: collapsed, in: window).maxX, 1088, accuracy: 0.01)
    }

    func testPillDraggedToLeftEdgeStaysThereWhenCollapsed() {
        let dragged = NSRect(origin: NSPoint(x: 112, y: 300), size: expanded)
        let spot = HUDPlacement(pill: dragged, in: window)
        XCTAssertEqual(spot.frame(size: collapsed, in: window).minX, 112, accuracy: 0.01)
    }

    func testDraggedSpotRoundTrips() {
        let dragged = NSRect(origin: NSPoint(x: 431, y: 222), size: expanded)
        let frame = HUDPlacement(pill: dragged, in: window).frame(size: expanded, in: window)
        XCTAssertEqual(frame.minX, 431, accuracy: 0.01)
        XCTAssertEqual(frame.minY, 222, accuracy: 0.01)
    }

    func testBottomRightSpotFollowsToSmallerWindow() {
        let pill = NSRect(origin: NSPoint(x: 808, y: 62), size: expanded)
        let small = NSRect(x: 0, y: 0, width: 500, height: 300)
        let frame = HUDPlacement(pill: pill, in: window).frame(size: expanded, in: small)
        XCTAssertEqual(frame.maxX, 488, accuracy: 0.01)
        XCTAssertEqual(frame.minY, 12, accuracy: 0.01)
    }

    func testWindowNarrowerThanPillStaysFinite() {
        let tiny = NSRect(x: 0, y: 0, width: 120, height: 80)
        let spot = HUDPlacement(pill: NSRect(origin: NSPoint(x: 5, y: 5), size: expanded), in: tiny)
        XCTAssertTrue((-1...2).contains(spot.x) && (-1...2).contains(spot.y))
    }

    func testOutsideSpotsTouchTheWindowFromOutside() {
        func frame(_ x: CGFloat, _ y: CGFloat) -> NSRect {
            HUDPlacement(x: x, y: y).frame(size: collapsed, in: window, outside: true)
        }
        XCTAssertEqual(frame(1, 0).minY, 758)
        XCTAssertEqual(frame(0, 1).maxY, 42)
        XCTAssertEqual(frame(0, 0.5).maxX, 92)
        XCTAssertEqual(frame(1, 0.5).minX, 1108)
    }
}
