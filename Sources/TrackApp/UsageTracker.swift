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
    /// Today's time on other devices: device name to bundle ID to seconds.
    @Published var elsewhere: [String: [String: TimeInterval]] = [:]
    /// Today's visits in order. Not published, because the numbers above already change with it.
    private(set) var visits: [Visit] = []
    private var sessionBundleID: String?
    private var lastApp: String?
    private var lastLink: String?
    private var lastTimestamp: Date = Date()

    /// `paused` keeps showing the app without counting, for while TrackApp's own windows are in use.
    /// `link` is the open tab when the app is a browser.
    func tick(currentApp: NSRunningApplication?, link: String? = nil, paused: Bool = false, now: Date = Date()) {
        let elapsed = now.timeIntervalSince(lastTimestamp)

        if !paused, let lastID = lastApp, var entry = usages[lastID] {
            entry.seconds += elapsed
            // shortcut: a tick counts in the hour it started, split it if ticks get longer than a second.
            entry.hours[Calendar.current.component(.hour, from: lastTimestamp), default: 0] += elapsed
            usages[lastID] = entry
            sessionSeconds += elapsed
            addVisit(Visit(app: lastID, start: Self.wholeSeconds(lastTimestamp), end: Self.wholeSeconds(now), link: lastLink))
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
        lastLink = link
        lastTimestamp = now
    }

    /// Makes the last visit longer when this one continues it.
    private func addVisit(_ visit: Visit) {
        guard visit.seconds > 0 else { return }
        // The browser answers a moment after it comes to the front, so that moment belongs to the first link.
        if let last = visits.last, last.app == visit.app, last.link == nil, last.end == visit.start, last.seconds <= 3 {
            visits[visits.count - 1].link = visit.link
        }
        if let last = visits.last, last.app == visit.app, last.link == visit.link, last.end == visit.start {
            visits[visits.count - 1].end = visit.end
        } else {
            visits.append(visit)
        }
    }

    private static func wholeSeconds(_ date: Date) -> Int { Int(date.timeIntervalSince1970.rounded()) }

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

    func restore(visits: [Visit]) { self.visits = visits }

    func reset() {
        usages = [:]
        visits = []
        lastApp = nil
        currentBundleID = nil
        lastTimestamp = Date()
    }

    /// The current app with today's time on all devices.
    var currentUsage: AppUsage? {
        guard let id = currentBundleID, var usage = usages[id] else { return nil }
        for apps in elsewhere.values { usage.seconds += apps[id] ?? 0 }
        return usage
    }
}
