import Foundation
import AppKit

// MARK: - Codable model

private struct StorageFile: Codable {
    // day-string (yyyy-MM-dd) → [bundleID → UsageRecord]
    var days: [String: [String: UsageRecord]]
}

struct UsageRecord: Codable {
    var appName: String
    var seconds: TimeInterval
    /// Local hour (0 to 23) to whole seconds. Missing in days saved before hours were tracked.
    var hours: [Int: Int]?
}

// MARK: - DataStore

@MainActor
final class DataStore: ObservableObject {

    // ~/Library/Application Support/com.tuum.trackapp/usage.json
    nonisolated static let defaultURL: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = support.appendingPathComponent("com.tuum.trackapp", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("usage.json")
    }()

    private var file: JSONFile<StorageFile>
    private let visitsFolder: URL
    private var visitFiles: [String: JSONFile<[Visit]>] = [:]
    private var visits: [String: [Visit]] = [:]
    private var linkHours: [String: LinkHours] = [:]
    /// Everything saved so far: day (yyyy-MM-dd) to bundle ID to usage.
    @Published private(set) var days: [String: [String: UsageRecord]] = [:]
    /// The day the tracker's numbers belong to. Every save goes to this day.
    private var activeDay: String

    init(fileURL: URL = DataStore.defaultURL, now: Date = Date()) {
        file = JSONFile(url: fileURL)
        visitsFolder = fileURL.deletingLastPathComponent().appendingPathComponent("visits", isDirectory: true)
        try? FileManager.default.createDirectory(at: visitsFolder, withIntermediateDirectories: true)
        activeDay = Self.dayString(for: now)
        days = file.load(now: now)?.days ?? [:]
    }

    /// The visits of a day (yyyy-MM-dd) in order, read once from its own file.
    func visits(on day: String) -> [Visit] {
        if let known = visits[day] { return known }
        var file = JSONFile<[Visit]>(url: visitsFolder.appendingPathComponent("\(day).json"))
        let loaded = file.load() ?? []
        visitFiles[day] = file
        visits[day] = loaded
        return loaded
    }

    /// Time per link and hour of a day (yyyy-MM-dd).
    func linkHours(on day: String) -> LinkHours {
        if let known = linkHours[day] { return known }
        let hours = Self.linkHours(visits(on: day))
        linkHours[day] = hours
        return hours
    }

    static func linkHours(_ visits: [Visit]) -> LinkHours {
        visits.reduce(into: [:]) { hours, visit in
            guard let link = visit.link else { return }
            hours[visit.app, default: [:]][link, default: [:]].merge(visit.hours, uniquingKeysWith: +)
        }
    }

    // MARK: Day helper

    nonisolated static func dayString(for date: Date = Date()) -> String {
        DateFormatter.day.string(from: date)
    }

    func totalSeconds(on date: Date) -> TimeInterval {
        (days[Self.dayString(for: date)] ?? [:]).values.reduce(0) { $0 + $1.seconds }
    }

    // MARK: Restore

    /// Seed tracker with today's persisted totals on launch.
    func restoreToday(into tracker: UsageTracker) {
        tracker.restore(visits: visits(on: activeDay))
        guard let records = days[activeDay] else { return }
        for (bundleID, record) in records {
            tracker.restore(bundleID: bundleID,
                            name: record.appName,
                            icon: Self.icon(for: bundleID),
                            seconds: record.seconds,
                            hours: (record.hours ?? [:]).mapValues(TimeInterval.init))
        }
    }

    // MARK: Flush

    /// Replace the active day's records with the tracker's numbers, which start from those records.
    func flush(_ tracker: UsageTracker) {
        if tracker.visits != visits(on: activeDay) {
            visits[activeDay] = tracker.visits
            linkHours[activeDay] = nil
            visitFiles[activeDay]?.save(tracker.visits)
        }
        days[activeDay] = tracker.usages.filter { $0.value.seconds > 0 }.mapValues { usage in
            let hours = usage.hours.mapValues { Int($0.rounded()) }.filter { $0.value > 0 }
            return UsageRecord(appName: usage.name, seconds: usage.seconds, hours: hours.isEmpty ? nil : hours)
        }
        file.save(StorageFile(days: days))
    }

    /// On a new date, close the old day and continue with what is already saved for the new one.
    func rollOverIfNeeded(_ tracker: UsageTracker, now: Date = Date()) {
        let today = Self.dayString(for: now)
        guard today != activeDay else { return }
        flush(tracker)
        tracker.reset()
        activeDay = today
        restoreToday(into: tracker)
    }

    static func icon(for bundleID: String) -> NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
    }
}

// MARK: - DateFormatter

private extension DateFormatter {
    static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = .autoupdatingCurrent
        return f
    }()
}
