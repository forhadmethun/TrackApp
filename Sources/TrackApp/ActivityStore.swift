import Foundation

/// What time on a website is spent on, such as "Code review".
struct Activity: Hashable {
    let name: String
    let category: AppCategory

    /// Divides an app's time by category: links count for their activity, the rest for the app's own category.
    static func split(
        _ seconds: Double, own: AppCategory, links: [String: Int], activity: (String) -> Activity
    ) -> [AppCategory: Double] {
        var split: [AppCategory: Double] = [:]
        for (link, time) in links { split[activity(link).category, default: 0] += Double(time) }
        let rest = seconds - split.values.reduce(0, +)
        if rest > 0 { split[own, default: 0] += rest }
        return split
    }
}

/// Finds the activity for a link: the user's rules first, then a few known ones, then the site itself.
@MainActor
final class ActivityStore: ObservableObject {
    struct Rule: Codable, Hashable {
        /// Also matches subdomains.
        var host: String
        /// Text the link must contain. Empty means the whole site.
        var text: String
        var name: String
        var category: AppCategory

        func matches(_ link: String, host linkHost: String) -> Bool {
            (host.isEmpty || linkHost == host || linkHost.hasSuffix("." + host)) && (text.isEmpty || link.contains(text))
        }
    }

    private static let known = [
        Rule(host: "", text: "/-/merge_requests", name: "Code review", category: .coding),
        Rule(host: "github.com", text: "/pull", name: "Code review", category: .coding),
        Rule(host: "mail.google.com", text: "", name: "Mail", category: .communication),
        Rule(host: "outlook.office.com", text: "", name: "Mail", category: .communication),
        Rule(host: "outlook.office365.com", text: "", name: "Mail", category: .communication),
        Rule(host: "outlook.live.com", text: "", name: "Mail", category: .communication),
        Rule(host: "outlook.cloud.microsoft", text: "", name: "Mail", category: .communication),
        Rule(host: "localhost", text: "", name: "Local development", category: .coding),
        Rule(host: "127.0.0.1", text: "", name: "Local development", category: .coding),
    ]

    /// The most exact rule first.
    @Published private(set) var rules: [Rule]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        rules = defaults.data(forKey: "activityRules").flatMap { try? JSONDecoder().decode([Rule].self, from: $0) } ?? []
    }

    /// Stands in for a link that must not leave its Mac. No link starts with "#".
    nonisolated static func code(_ activity: Activity) -> String { "#\(activity.category.rawValue)#\(activity.name)" }

    nonisolated static func isCode(_ link: String) -> Bool { link.hasPrefix("#") }

    func activity(for link: String) -> Activity {
        if Self.isCode(link) {
            let parts = link.split(separator: "#", maxSplits: 1)
            return Activity(name: parts.count > 1 ? String(parts[1]) : "", category: AppCategory(rawValue: String(parts.first ?? "")) ?? .other)
        }
        let host = Self.host(of: link)
        guard let rule = (rules + Self.known).first(where: { $0.matches(link, host: host) }) else {
            return Activity(name: host, category: .browsing)
        }
        return Activity(name: rule.name, category: rule.category)
    }

    func add(_ rule: Rule) {
        rules.removeAll { $0.host == rule.host && $0.text == rule.text }
        rules.append(rule)
        rules.sort { ($0.text.count, $0.host.count, $1.host) > ($1.text.count, $1.host.count, $0.host) }
        save()
    }

    func remove(_ rule: Rule) {
        rules.removeAll { $0 == rule }
        save()
    }

    nonisolated static func host(of link: String) -> String { String(link.prefix { $0 != "/" }) }

    private func save() { defaults.set(try? JSONEncoder().encode(rules), forKey: "activityRules") }
}
