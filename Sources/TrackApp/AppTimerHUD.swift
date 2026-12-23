import AppKit
import SwiftUI
import Combine

/// Keeps the floating timer attached to the window of the app being tracked.
@MainActor
final class AppTimerHUDController {
    private var panel: HUDPanel?
    private var cancellables = Set<AnyCancellable>()
    private var state: HUDState!
    private var tracker: UsageTracker!
    private var dockedBundleID: String?
    private var contentSize = NSSize(width: 280, height: 44)
    private var wasCollapsed = false

    private var followTimer: Timer?
    private var followedWindow: NSRect?
    private var lastWindowChange = Date.distantPast

    func show(tracker: UsageTracker, state: HUDState, limits: LimitStore) {
        self.tracker = tracker
        self.state = state

        let hosting = NSHostingView(rootView: AppTimerHUDView(tracker: tracker, state: state, limits: limits) { [weak self] size in
            // Resizing the window from inside a layout pass is not allowed.
            DispatchQueue.main.async { self?.contentSizeChanged(size) }
        })
        // The controller sizes the panel from the content it measures.
        hosting.sizingOptions = []

        let panel = HUDPanel(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isOpaque = false
        panel.contentView = hosting
        panel.onDragEnd = { [weak self] in self?.rememberPlacement() }
        self.panel = panel

        // @Published emits before it stores, so everything below reads the state on the next turn.
        tracker.$currentBundleID
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] bundleID in
                // Idle has no app: leave the pill where it is.
                guard let self, let bundleID else { return }
                self.dockedBundleID = bundleID
                self.place(animated: true)
                self.follow()
            }
            .store(in: &cancellables)

        Publishers.Merge3(
            state.$settings.removeDuplicates().map { _ in () },
            state.$placement.removeDuplicates().map { _ in () },
            state.$isVisible.removeDuplicates().map { _ in () }
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in self?.update() }
        .store(in: &cancellables)
    }

    private func update() {
        guard let panel else { return }
        panel.alphaValue = state.settings.opacity
        guard state.isVisible else { return panel.orderOut(nil) }
        place(animated: false)
        panel.orderFrontRegardless()
        follow()
    }

    private func contentSizeChanged(_ size: NSSize) {
        contentSize = size
        let animated = state.isCollapsed != wasCollapsed
        wasCollapsed = state.isCollapsed
        place(animated: animated)
    }

    private func place(animated: Bool) {
        guard let panel, !panel.isDragging, let window = containerFrame() else { return }
        followedWindow = window
        let target = state.placement.frame(size: contentSize, in: window, outside: state.settings.isOutside)
        panel.setFrame(clamp(target, near: window), display: true, animate: animated)
    }

    private func rememberPlacement() {
        guard let panel, let window = containerFrame() else { return }
        state.settings.isOutside = false
        state.placement = HUDPlacement(pill: panel.frame, in: window)
    }

    // MARK: - Following the window

    /// Checks slowly while the window rests and every frame while it moves. Stops while hidden or idle.
    private func follow() {
        followTimer?.invalidate()
        guard state.isVisible, tracker.currentUsage != nil else { return }
        let window = containerFrame()
        if window != followedWindow {
            lastWindowChange = Date()
            place(animated: false)
        }
        let isMoving = Date().timeIntervalSince(lastWindowChange) < 0.5
        let timer = Timer(timeInterval: isMoving ? 1.0 / 60 : 0.1, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }
        RunLoop.main.add(timer, forMode: .common)
        followTimer = timer
    }

    /// The docked app's front window, or the screen when it has none.
    private func containerFrame() -> NSRect? {
        WindowFinder.frontWindowFrame(forBundleID: dockedBundleID) ?? NSScreen.main?.visibleFrame
    }

    /// Keeps the pill on the screen that shows most of its window.
    private func clamp(_ rect: NSRect, near window: NSRect) -> NSRect {
        func shared(_ screen: NSScreen) -> CGFloat {
            let overlap = screen.frame.intersection(window)
            return overlap.width * overlap.height
        }
        guard let bounds = NSScreen.screens.max(by: { shared($0) < shared($1) })?.visibleFrame else { return rect }
        var r = rect
        if r.minX < bounds.minX + 4 { r.origin.x = bounds.minX + 4 }
        if r.maxX > bounds.maxX - 4 { r.origin.x = bounds.maxX - 4 - r.width }
        if r.maxY > bounds.maxY - 2 { r.origin.y = bounds.maxY - 2 - r.height }
        if r.minY < bounds.minY + 4 { r.origin.y = bounds.minY + 4 }
        return r
    }
}
