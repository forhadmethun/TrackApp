import AppKit
import Combine

@MainActor
final class UsageTracker: ObservableObject {
    struct AppUsage: Identifiable, Equatable {
        let id: String
        let name: String
        let icon: NSImage?
        var seconds: TimeInterval
        /// Local hour (0 to 23) to seconds. Empty for time saved before hours were tracked.
        var hours: [Int: TimeInterval] = [:]

        static func == (lhs: AppUsage, rhs: AppUsage) -> Bool {
            lhs.id == rhs.id && lhs.seconds == rhs.seconds && lhs.name == rhs.name
        }
    }

    @Published private(set) var usages: [String: AppUsage] = [:]
    @Published private(set) var currentBundleID: String?
    /// Time in the current app since switching to it. Idle pauses it; only another app restarts it.
    @Published private(set) var sessionSeconds: TimeInterval = 0
    private var sessionBundleID: String?
    private var lastApp: String?
    private var lastTimestamp: Date = Date()

    /// `paused` keeps showing the app without counting, for while TrackApp's own windows are in use.
    func tick(currentApp: NSRunningApplication?, paused: Bool = false, now: Date = Date()) {
        let elapsed = now.timeIntervalSince(lastTimestamp)

        if !paused, let lastID = lastApp, var entry = usages[lastID] {
            entry.seconds += elapsed
            // shortcut: a tick counts in the hour it started, split it if ticks get longer than a second.
            entry.hours[Calendar.current.component(.hour, from: lastTimestamp), default: 0] += elapsed
            usages[lastID] = entry
            sessionSeconds += elapsed
        }

        if let app = currentApp, let bundleID = app.bundleIdentifier {
            if usages[bundleID] == nil {
                usages[bundleID] = AppUsage(
                    id: bundleID,
                    name: app.localizedName ?? bundleID,
                    icon: app.icon,
                    seconds: 0
                )
            }
            lastApp = bundleID
            if sessionBundleID != bundleID {
                sessionBundleID = bundleID
                sessionSeconds = 0
            }
            if currentBundleID != bundleID { currentBundleID = bundleID }
        } else {
            lastApp = nil
            if currentBundleID != nil { currentBundleID = nil }
        }
        lastTimestamp = now
    }

    var sortedTopApps: [AppUsage] {
        usages.values.sorted { $0.seconds > $1.seconds }
    }

    var totalSeconds: TimeInterval {
        usages.values.reduce(0) { $0 + $1.seconds }
    }

    /// Seed an entry from persisted storage without disturbing the live-tick state.
    func restore(bundleID: String, name: String, icon: NSImage?, seconds: TimeInterval, hours: [Int: TimeInterval]) {
        usages[bundleID] = AppUsage(id: bundleID, name: name, icon: icon, seconds: seconds, hours: hours)
    }

    func reset() {
        usages = [:]
        lastApp = nil
        currentBundleID = nil
        lastTimestamp = Date()
    }

    var currentUsage: AppUsage? {
        guard let id = currentBundleID else { return nil }
        return usages[id]
    }
}
