import Foundation

/// Bundle ID to link to hour to seconds, for one day.
typealias LinkHours = [String: [String: [Int: Int]]]

/// Website time by activity, over any days and browsers.
struct WebsiteReport {
    struct Item: Identifiable {
        let activity: Activity
        /// The longest first.
        let links: [(link: String, seconds: Int)]
        var id: Activity { activity }
        var seconds: Int { links.reduce(0) { $0 + $1.seconds } }
    }

    let items: [Item]
    var total: Int { items.reduce(0) { $0 + $1.seconds } }

    init(links days: [LinkHours], hours range: Range<Int> = 0..<24, activity: (String) -> Activity) {
        var links: [String: Int] = [:]
        for day in days {
            for app in day.values {
                for (link, hours) in app {
                    let seconds = hours.filter { range.contains($0.key) }.values.reduce(0, +)
                    if seconds > 0 { links[link, default: 0] += seconds }
                }
            }
        }
        items = Dictionary(grouping: links) { activity($0.key) }
            .map { activity, links in
                Item(activity: activity, links: links.map { (link: $0.key, seconds: $0.value) }
                    .sorted { ($0.seconds, $1.link) > ($1.seconds, $0.link) })
            }
            .sorted { ($0.seconds, $1.activity.name) > ($1.seconds, $0.activity.name) }
    }
}
