import SwiftUI

struct AppTimerHUDView: View {
    @ObservedObject var tracker: UsageTracker
    @ObservedObject var state: HUDState
    @ObservedObject var limits: LimitStore
    var onResize: (CGSize) -> Void
    @State private var hovered = false
    @Environment(\.colorScheme) private var colorScheme

    private var settings: TimerSettings { state.settings }
    private var size: CGFloat { settings.size }
    private var passedLimit: TimeInterval? { tracker.currentUsage.flatMap(limits.passedLimit) }
    private var secondary: AnyShapeStyle { passedLimit == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.white.opacity(0.85)) }

    var body: some View {
        content
            .padding(.horizontal, size * 0.85)
            .padding(.vertical, size * 0.4)
            .fixedSize()
            .background { background }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { onResize($0) }
            .opacity(tracker.currentUsage == nil ? 0.55 : 1.0)
            .animation(.easeOut(duration: 0.25), value: tracker.currentUsage == nil)
            .onHover { hovered = $0 }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // White text on the red background, also in light mode.
            .environment(\.colorScheme, passedLimit == nil ? colorScheme : .dark)
    }

    private var background: some View {
        VisualEffectBackground()
            .overlay { if passedLimit != nil { Color(red: 0.70, green: 0.15, blue: 0.12) } }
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
    }

    @ViewBuilder
    private var content: some View {
        if let usage = tracker.currentUsage {
            HStack(spacing: size * 0.65) {
                if state.layout != .timeOnly { appIcon(usage.icon) }
                if state.layout == .full { labels(usage) }
                if let passedLimit {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: size))
                        .foregroundStyle(.white)
                        .help("Over your limit of \(TimeText.short(passedLimit)) for \(usage.name)")
                        .accessibilityLabel("Over the daily limit")
                }
                times(usage)
                buttons
            }
        } else {
            HStack(spacing: size * 0.5) {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: size * 0.85, weight: .semibold))
                    .foregroundStyle(.secondary)
                if state.layout == .full {
                    Text("Idle")
                        .font(font(0.92, .medium))
                        .foregroundStyle(.secondary)
                }
                buttons
            }
        }
    }

    private func labels(_ usage: UsageTracker.AppUsage) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(usage.name)
                .font(font(0.92, .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: size * 11, alignment: .leading)
            if settings.showsSession {
                Text("This session")
                    .font(font(0.77, .medium))
                    .foregroundStyle(secondary)
            }
        }
    }

    private func times(_ usage: UsageTracker.AppUsage) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(TimeText.clock(usage.seconds, seconds: settings.showsSeconds))
                .font(font(1, .bold))
                .foregroundStyle(.primary)
                .help("Today in \(usage.name)\(split(usage))")
            if settings.showsSession {
                Text(TimeText.clock(tracker.sessionSeconds, seconds: settings.showsSeconds))
                    .font(font(0.77, .medium))
                    .foregroundStyle(secondary)
                    .help("Since you switched to \(usage.name)")
            }
        }
        .monospacedDigit()
        .contentTransition(.numericText())
    }

    /// ": This Mac 1h 02m, Work 40m" when another device used the app today.
    private func split(_ usage: UsageTracker.AppUsage) -> String {
        let others = tracker.elsewhere.compactMap { device, apps in apps[usage.id].map { (device, $0) } }.sorted { $0 < $1 }
        guard !others.isEmpty else { return "" }
        let here = usage.seconds - others.reduce(0) { $0 + $1.1 }
        return ": " + ([("This Mac", here)] + others).map { "\($0) \(TimeText.short($1))" }.joined(separator: ", ")
    }

    private func font(_ scale: CGFloat, _ weight: Font.Weight) -> Font {
        .system(size: size * scale, weight: weight, design: settings.font.design)
    }

    private func appIcon(_ icon: NSImage?) -> some View {
        Group {
            if let icon {
                Image(nsImage: icon).resizable()
            } else {
                RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(.gray.opacity(0.4))
            }
        }
        .frame(width: size * 1.7, height: size * 1.7)
        .accessibilityHidden(true)
    }

    // MARK: Buttons

    @ViewBuilder
    private var buttons: some View {
        if settings.layout == .full {
            HStack(spacing: 6) {
                if state.layout == .full {
                    button("xmark", "Hide timer (re-open from sidebar or menu bar)") { state.isVisible = false }
                }
                button(state.isCollapsed ? "chevron.left.2" : "chevron.right.2",
                       state.isCollapsed ? "Expand" : "Minimize") { state.isCollapsed.toggle() }
            }
        }
    }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(secondary)
                .frame(width: 18, height: 18)
                .background(.white.opacity(hovered ? 0.18 : 0.06), in: Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}
