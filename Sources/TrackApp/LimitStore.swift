import Foundation

/// Daily limits per app and daily goals per category, in minutes. Nothing is set at first.
@MainActor
final class LimitStore: ObservableObject {
    /// Bundle ID to minutes.
    @Published var limits: [String: Int] { didSet { defaults.set(limits, forKey: "appLimits") } }
    /// `AppCategory` raw value to minutes.
    @Published var goals: [String: Int] { didSet { defaults.set(goals, forKey: "categoryGoals") } }
    /// Bundle ID to the last day its limit was announced.
    private var announced: [String: String] { didSet { defaults.set(announced, forKey: "announcedLimits") } }
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        limits = defaults.dictionary(forKey: "appLimits") as? [String: Int] ?? [:]
        goals = defaults.dictionary(forKey: "categoryGoals") as? [String: Int] ?? [:]
        announced = defaults.dictionary(forKey: "announcedLimits") as? [String: String] ?? [:]
    }

    /// The app's limit in seconds once today's time has reached it.
    func passedLimit(_ usage: UsageTracker.AppUsage) -> TimeInterval? {
        guard let minutes = limits[usage.id], usage.seconds >= TimeInterval(minutes * 60) else { return nil }
        return TimeInterval(minutes * 60)
    }

    /// True once per app and day.
    func shouldNotify(_ usage: UsageTracker.AppUsage, day: String) -> Bool {
        guard passedLimit(usage) != nil, announced[usage.id] != day else { return false }
        announced[usage.id] = day
        return true
    }
}
