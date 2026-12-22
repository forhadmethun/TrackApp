import AppKit
import SwiftUI
import Combine

@MainActor
final class HUDState: ObservableObject {
    @Published var isCollapsed = false
    @Published var isVisible = true
}

/// Where the pill sits, as a share of the free space inside its window (0 = left/top, 1 = right/bottom).
/// A share, not a point, so the spot survives collapsing, resizing and switching windows.
struct HUDPlacement: Codable, Equatable {
    var x: CGFloat
    var y: CGFloat

    static let standard = HUDPlacement(x: 1, y: 0.25)
    private static let inset: CGFloat = 12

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

    func frame(size: NSSize, in window: NSRect) -> NSRect {
        let free = Self.freeSpace(size: size, in: window)
        return NSRect(
            x: window.minX + Self.inset + free.width * x,
            y: window.maxY - Self.inset - free.height * y - size.height,
            width: size.width,
            height: size.height
        )
    }

    private static func freeSpace(size: NSSize, in window: NSRect) -> NSSize {
        NSSize(width: max(1, window.width - size.width - 2 * inset),
               height: max(1, window.height - size.height - 2 * inset))
    }
}

@MainActor
final class AppTimerHUDController {
    private var panel: NSPanel?
    private var cancellables = Set<AnyCancellable>()
    private var state: HUDState!
    private var tracker: UsageTracker?
    private var placement = HUDPlacement.standard
    private var isPlacing = false
    private var dockedBundleID: String?

    private static let placementKey = "hudPlacement"
    private let expandedSize = NSSize(width: 280, height: 44)
    private let collapsedSize = NSSize(width: 110, height: 40)

    func show(tracker: UsageTracker, state: HUDState) {
        self.tracker = tracker
        self.state = state
        if let data = UserDefaults.standard.data(forKey: Self.placementKey),
           let saved = try? JSONDecoder().decode(HUDPlacement.self, from: data) {
            placement = saved
        }

        let view = AppTimerHUDView(tracker: tracker, state: state)
        let hosting = NSHostingView(rootView: view)
        // The controller sizes the panel; otherwise the outgoing layout widens it mid-collapse.
        hosting.sizingOptions = []

        let panel = HUDPanel(
            contentRect: NSRect(origin: .zero, size: expandedSize),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isMovableByWindowBackground = true
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isOpaque = false
        panel.contentView = hosting
        self.panel = panel

        // Reposition to the active app's window whenever the active app changes.
        tracker.$currentBundleID
            .removeDuplicates()
            .sink { [weak self] bundleID in
                // Idle has no app: leave the pill where it is.
                guard let self, let bundleID else { return }
                self.dockedBundleID = bundleID
                self.place(collapsed: self.state.isCollapsed)
            }
            .store(in: &cancellables)

        // Resize panel when the SwiftUI collapse state flips.
        state.$isCollapsed
            .removeDuplicates()
            // @Published emits before it stores; resizing now would redraw the old layout.
            .receive(on: DispatchQueue.main)
            .sink { [weak self] collapsed in
                guard let self else { return }
                self.place(collapsed: collapsed)
            }
            .store(in: &cancellables)

        // Remember where the user drags the pill.
        NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                // Our own animated moves can overlap a click in another app, so skip those.
                guard let self, !self.isPlacing, NSEvent.pressedMouseButtons != 0 else { return }
                self.rememberPlacement()
            }
        }

        // Show / hide the panel reactively based on shared state.
        state.$isVisible
            .removeDuplicates()
            .sink { [weak self] visible in
                guard let self, let panel = self.panel else { return }
                if visible {
                    // Re-snap to active window every time it returns.
                    self.place(collapsed: self.state.isCollapsed)
                    panel.orderFrontRegardless()
                } else {
                    panel.orderOut(nil)
                }
            }
            .store(in: &cancellables)

        place(collapsed: state.isCollapsed)
        if state.isVisible { panel.orderFrontRegardless() }
    }

    private func place(collapsed: Bool) {
        guard let panel, let window = containerFrame() else { return }
        let target = placement.frame(size: collapsed ? collapsedSize : expandedSize, in: window)
        isPlacing = true
        defer { isPlacing = false }
        panel.setFrame(clamp(target, to: NSScreen.main), display: true, animate: true)
    }

    private func rememberPlacement() {
        guard let panel, let window = containerFrame() else { return }
        placement = HUDPlacement(pill: panel.frame, in: window)
        UserDefaults.standard.set(try? JSONEncoder().encode(placement), forKey: Self.placementKey)
    }

    /// The docked app's front window, or the screen when it has none.
    private func containerFrame() -> NSRect? {
        WindowFinder.frontWindowFrame(forBundleID: dockedBundleID) ?? NSScreen.main?.visibleFrame
    }

    private func clamp(_ rect: NSRect, to screen: NSScreen?) -> NSRect {
        guard let screen else { return rect }
        let bounds = screen.visibleFrame
        var r = rect
        if r.minX < bounds.minX + 4 { r.origin.x = bounds.minX + 4 }
        if r.maxX > bounds.maxX - 4 { r.origin.x = bounds.maxX - 4 - r.width }
        if r.maxY > bounds.maxY - 2 { r.origin.y = bounds.maxY - 2 - r.height }
        if r.minY < bounds.minY + 4 { r.origin.y = bounds.minY + 4 }
        return r
    }
}

final class HUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

struct AppTimerHUDView: View {
    @ObservedObject var tracker: UsageTracker
    @ObservedObject var state: HUDState
    @State private var refreshTick = Date()
    @State private var hovered = false

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            VisualEffectBackground()
                .clipShape(Capsule(style: .continuous))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.28), .white.opacity(0.05)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
                .shadow(color: .black.opacity(0.40), radius: 18, y: 8)
                .shadow(color: .black.opacity(0.20), radius: 4, y: 1)

            content
                .padding(.horizontal, state.isCollapsed ? 10 : 12)
                .padding(.vertical, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(tracker.currentUsage == nil ? 0.55 : 1.0)
        .animation(.easeOut(duration: 0.25), value: tracker.currentUsage == nil)
        .onReceive(timer) { refreshTick = $0 }
        .onHover { hovered = $0 }
    }

    @ViewBuilder
    private var content: some View {
        if let usage = tracker.currentUsage {
            HStack(spacing: state.isCollapsed ? 6 : 9) {
                appIcon(usage: usage)

                if !state.isCollapsed {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(usage.name)
                            .font(.system(.callout, design: .rounded, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text("This session")
                            .font(.system(.caption, design: .rounded, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .transition(.opacity.combined(with: .move(edge: .leading)))

                    Spacer(minLength: 4)
                }

                VStack(alignment: .trailing, spacing: 0) {
                    Text(formatTime(usage.seconds))
                        .font(.system(state.isCollapsed ? .footnote : .callout, design: .rounded, weight: .bold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.white, .white.opacity(0.78)],
                                startPoint: .top, endPoint: .bottom
                            )
                        )
                        .help("Today in \(usage.name)")
                    Text(formatTime(tracker.sessionSeconds))
                        .font(.system(state.isCollapsed ? .caption2 : .caption, design: .rounded, weight: .medium))
                        .foregroundStyle(.secondary)
                        .help("Since you switched to \(usage.name)")
                }
                .monospacedDigit()
                .contentTransition(.numericText())
                .fixedSize()

                if !state.isCollapsed {
                    PulsingDot()
                }

                if !state.isCollapsed {
                    closeButton
                }
                collapseButton
            }
            .id(usage.id + (state.isCollapsed ? "_c" : "_e"))
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: state.isCollapsed)
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: usage.id)
        } else {
            HStack(spacing: 6) {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                if !state.isCollapsed {
                    Text("Idle")
                        .font(.system(.callout, design: .rounded, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    closeButton
                }
                collapseButton
            }
        }
    }

    private func appIcon(usage: UsageTracker.AppUsage) -> some View {
        ZStack {
            Circle()
                .fill(
                    AngularGradient(
                        gradient: Gradient(colors: [.purple, .pink, .orange, .purple]),
                        center: .center
                    )
                )
                .frame(width: state.isCollapsed ? 22 : 26, height: state.isCollapsed ? 22 : 26)
                .blur(radius: 2)
                .opacity(0.55)

            if let icon = usage.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: state.isCollapsed ? 18 : 22, height: state.isCollapsed ? 18 : 22)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(.gray.opacity(0.4))
                    .frame(width: state.isCollapsed ? 18 : 22, height: state.isCollapsed ? 18 : 22)
            }
        }
    }

    private var collapseButton: some View {
        Button {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                state.isCollapsed.toggle()
            }
        } label: {
            Image(systemName: state.isCollapsed ? "chevron.left.2" : "chevron.right.2")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
                .background(.white.opacity(hovered ? 0.12 : 0.06), in: Circle())
        }
        .buttonStyle(.plain)
        .help(state.isCollapsed ? "Expand" : "Collapse")
    }

    private var closeButton: some View {
        Button {
            state.isVisible = false
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
                .background(.white.opacity(hovered ? 0.18 : 0.06), in: Circle())
        }
        .buttonStyle(.plain)
        .help("Hide timer (re-open from sidebar or menu bar)")
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let h = Int(seconds) / 3600
        let m = (Int(seconds) % 3600) / 60
        let s = Int(seconds) % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }
}
