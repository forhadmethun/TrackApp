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

    private let fileURL: URL
    /// Everything saved so far: day (yyyy-MM-dd) to bundle ID to usage.
    @Published private(set) var days: [String: [String: UsageRecord]] = [:]
    /// The day the tracker's numbers belong to. Every save goes to this day.
    private var activeDay: String
    private var canSave = true

    init(fileURL: URL = DataStore.defaultURL, now: Date = Date()) {
        self.fileURL = fileURL
        activeDay = Self.dayString(for: now)
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            days = try JSONDecoder().decode(StorageFile.self, from: Data(contentsOf: fileURL)).days
        } catch {
            keepUnreadableFile(now: now)
        }
    }

    /// Moves a file that can't be read out of the way, so saving never destroys it.
    private func keepUnreadableFile(now: Date) {
        let kept = fileURL.deletingLastPathComponent()
            .appendingPathComponent("usage-unreadable-\(Int(now.timeIntervalSince1970)).json")
        do {
            try FileManager.default.moveItem(at: fileURL, to: kept)
        } catch {
            canSave = false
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
        days[activeDay] = tracker.usages.filter { $0.value.seconds > 0 }.mapValues { usage in
            let hours = usage.hours.mapValues { Int($0.rounded()) }.filter { $0.value > 0 }
            return UsageRecord(appName: usage.name, seconds: usage.seconds, hours: hours.isEmpty ? nil : hours)
        }
        save()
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

    // MARK: Private

    private func save() {
        guard canSave, let data = try? JSONEncoder().encode(StorageFile(days: days)) else { return }
        try? data.write(to: fileURL, options: .atomic)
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
