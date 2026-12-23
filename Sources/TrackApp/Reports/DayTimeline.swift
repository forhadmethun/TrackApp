import Foundation

/// The visits of one day, grouped by app and device.
struct DayTimeline {
    struct Row: Identifiable {
        let app: String
        /// Nil for this Mac.
        let device: String?
        let name: String
        let category: AppCategory
        var visits: [Visit] = []
        var id: [String?] { [app, device] }
        var seconds: Int { visits.reduce(0) { $0 + $1.seconds } }

        /// `tolerance` in seconds makes short visits easier to point at.
        func visit(at time: Int, tolerance: Int) -> Visit? {
            func distance(_ visit: Visit) -> Int { max(visit.start - time, time - visit.end, 0) }
            return visits.min { distance($0) < distance($1) }.flatMap { distance($0) <= tolerance ? $0 : nil }
        }
    }

    /// In order. Visits to different pages of the same activity are joined.
    let visits: [Visit]
    private let activity: (String) -> Activity
    /// The app with the most time first.
    let rows: [Row]
    var start: Int { visits.first?.start ?? 0 }
    var end: Int { visits.map(\.end).max() ?? 0 }

    init(
        visits: [Visit], names: [String: String], category: (String) -> AppCategory,
        activity: @escaping (_ link: String) -> Activity = { Activity(name: $0, category: .browsing) }
    ) {
        let visits = Self.join(visits, activity: activity) { $0 == 0 }
        self.visits = visits
        self.activity = activity
        var rows: [[String?]: Row] = [:]
        for visit in visits {
            rows[[visit.app, visit.device], default: Row(
                app: visit.app, device: visit.device, name: names[visit.app] ?? visit.app, category: category(visit.app))]
                .visits.append(visit)
        }
        self.rows = rows.values.sorted { ($0.seconds, $1.name) > ($1.seconds, $0.name) }
    }

    /// The day in order. Visits shorter than `minimum` seconds are left out, and the visits they split are joined.
    func list(hidingUnder minimum: Int) -> [Visit] {
        Self.join(visits.filter { $0.seconds >= minimum }, activity: activity) { $0 < minimum }
    }

    /// What the visit was spent on, for browsers with website tracking.
    func activity(of visit: Visit) -> Activity? { visit.link.map(activity) }

    private static func join(_ visits: [Visit], activity: (String) -> Activity, ifGap: (Int) -> Bool) -> [Visit] {
        // Per device, because visits on two devices can happen at the same time.
        Dictionary(grouping: visits, by: \.device).values.flatMap { join(device: $0, activity: activity, ifGap: ifGap) }
            .sorted { ($0.start, $0.end, $0.device ?? "") < ($1.start, $1.end, $1.device ?? "") }
    }

    private static func join(device visits: [Visit], activity: (String) -> Activity, ifGap: (Int) -> Bool) -> [Visit] {
        visits.reduce(into: []) { list, visit in
            if let last = list.last, last.app == visit.app, ifGap(visit.start - last.end),
               last.link == visit.link || last.link.map(activity) == visit.link.map(activity) {
                list[list.count - 1].end = visit.end
            } else {
                list.append(visit)
            }
        }
    }
}
