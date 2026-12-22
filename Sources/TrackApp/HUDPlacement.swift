import AppKit

/// Where the pill sits, as a share of the free space inside its window (0 = left/top, 1 = right/bottom).
/// A share, not a point, so the spot survives collapsing, resizing and switching windows.
struct HUDPlacement: Codable, Equatable {
    var x: CGFloat
    var y: CGFloat

    static let standard = HUDPlacement(x: 1, y: 0.25)
    private static let inset: CGFloat = 12
    private static let outsideGap: CGFloat = 8

    init(x: CGFloat, y: CGFloat) {
        self.x = x
        self.y = y
    }

    init(pill: NSRect, in window: NSRect) {
        let free = Self.freeSpace(size: pill.size, in: window)
        // Bounded: a window barely larger than the pill would otherwise give a huge share.
        x = min(2, max(-1, (pill.minX - window.minX - Self.inset) / free.width))
        y = min(2, max(-1, (window.maxY - pill.maxY - Self.inset) / free.height))
    }

    func frame(size: NSSize, in window: NSRect, outside: Bool = false) -> NSRect {
        let free = Self.freeSpace(size: size, in: window)
        var frame = NSRect(
            x: window.minX + Self.inset + free.width * x,
            y: window.maxY - Self.inset - free.height * y - size.height,
            width: size.width,
            height: size.height
        )
        guard outside else { return frame }
        // Top and bottom spots go above and below the window, the others beside it.
        if y <= 0 {
            frame.origin.y = window.maxY + Self.outsideGap
        } else if y >= 1 {
            frame.origin.y = window.minY - Self.outsideGap - size.height
        } else if x < 0.5 {
            frame.origin.x = window.minX - Self.outsideGap - size.width
        } else {
            frame.origin.x = window.maxX + Self.outsideGap
        }
        return frame
    }

    private static func freeSpace(size: NSSize, in window: NSRect) -> NSSize {
        NSSize(width: max(1, window.width - size.width - 2 * inset),
               height: max(1, window.height - size.height - 2 * inset))
    }
}
