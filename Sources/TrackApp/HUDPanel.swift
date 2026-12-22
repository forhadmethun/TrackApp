import AppKit

/// The timer's window. It moves itself while dragged, so the controller knows exactly when a drag ends.
final class HUDPanel: NSPanel {
    var onDragEnd: () -> Void = {}
    var mouseLocation: () -> NSPoint = { NSEvent.mouseLocation }
    private(set) var isDragging = false
    private var grab: (mouse: NSPoint, origin: NSPoint)?

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            grab = (mouseLocation(), frame.origin)
            super.sendEvent(event)
        case .leftMouseDragged:
            guard let grab else { return super.sendEvent(event) }
            let mouse = mouseLocation()
            let dx = mouse.x - grab.mouse.x, dy = mouse.y - grab.mouse.y
            // A few points of movement is still a click.
            guard isDragging || hypot(dx, dy) > 3 else { return }
            isDragging = true
            setFrameOrigin(NSPoint(x: grab.origin.x + dx, y: grab.origin.y + dy))
        case .leftMouseUp:
            grab = nil
            guard isDragging else { return super.sendEvent(event) }
            isDragging = false
            // The pointer is still over any button it started on. Release elsewhere, so it isn't clicked.
            if let release = NSEvent.mouseEvent(
                with: .leftMouseUp, location: NSPoint(x: -10_000, y: -10_000), modifierFlags: [],
                timestamp: event.timestamp, windowNumber: windowNumber, context: nil,
                eventNumber: event.eventNumber, clickCount: 1, pressure: 0
            ) {
                super.sendEvent(release)
            }
            onDragEnd()
        default:
            super.sendEvent(event)
        }
    }
}
