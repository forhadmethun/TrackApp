import AppKit
import XCTest
@testable import TrackApp

@MainActor
final class HUDPanelTests: XCTestCase {
    private var mouse = NSPoint(x: 150, y: 120)

    func testDragMovesPanelAndDoesNotClickTheButtonUnderIt() {
        let (panel, clicks) = makePanel()
        var ended = 0
        panel.onDragEnd = { ended += 1 }
        send(.leftMouseDown, to: panel)
        mouse.x += 60; mouse.y -= 25
        send(.leftMouseDragged, to: panel)
        XCTAssertTrue(panel.isDragging)
        send(.leftMouseUp, to: panel)
        XCTAssertEqual(panel.frame.origin, NSPoint(x: 160, y: 75))
        XCTAssertEqual(ended, 1)
        XCTAssertFalse(panel.isDragging)
        XCTAssertEqual(clicks.count, 0)
    }

    func testTinyMovementIsNotADrag() {
        let (panel, _) = makePanel()
        panel.onDragEnd = { XCTFail("not a drag") }
        send(.leftMouseDown, to: panel)
        mouse.x += 2
        send(.leftMouseDragged, to: panel)
        send(.leftMouseUp, to: panel)
        XCTAssertEqual(panel.frame.origin, NSPoint(x: 100, y: 100))
    }

    private final class Clicks: NSView {
        var count = 0
        override func mouseUp(with event: NSEvent) {
            if bounds.contains(convert(event.locationInWindow, from: nil)) { count += 1 }
        }
    }

    private func makePanel() -> (HUDPanel, Clicks) {
        _ = NSApplication.shared
        let panel = HUDPanel(contentRect: NSRect(x: 100, y: 100, width: 200, height: 40),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let clicks = Clicks()
        panel.contentView = clicks
        panel.mouseLocation = { [unowned self] in mouse }
        return (panel, clicks)
    }

    private func send(_ type: NSEvent.EventType, to panel: HUDPanel) {
        panel.sendEvent(NSEvent.mouseEvent(
            with: type, location: NSPoint(x: 50, y: 20), modifierFlags: [], timestamp: 0,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
    }
}
