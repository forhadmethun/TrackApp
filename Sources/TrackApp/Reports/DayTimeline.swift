import Foundation

/// The visits of one day, grouped by app.
struct DayTimeline {
    struct Row: Identifiable {
        let id: String
        let name: String
        let category: AppCategory
        var visits: [Visit] = []
        var seconds: Int { visits.reduce(0) { $0 + $1.seconds } }

        /// `tolerance` in seconds makes short visits easier to point at.
        func visit(at time: Int, tolerance: Int) -> Visit? {
            func distance(_ visit: Visit) -> Int { max(visit.start - time, time - visit.end, 0) }
            return visits.min { distance($0) < distance($1) }.flatMap { distance($0) <= tolerance ? $0 : nil }
        }
    }

    let visits: [Visit]
    /// The app with the most time first.
    let rows: [Row]
    var start: Int { visits.first?.start ?? 0 }
    var end: Int { visits.last?.end ?? 0 }

    init(visits: [Visit], names: [String: String], category: (String) -> AppCategory) {
        self.visits = visits
        var rows: [String: Row] = [:]
        for visit in visits {
            rows[visit.app, default: Row(id: visit.app, name: names[visit.app] ?? visit.app, category: category(visit.app))]
                .visits.append(visit)
        }
        self.rows = rows.values.sorted { ($0.seconds, $1.name) > ($1.seconds, $0.name) }
    }

    /// The day in order. Visits shorter than `minimum` seconds are left out, and the visits they split are joined.
    func list(hidingUnder minimum: Int) -> [Visit] {
        visits.filter { $0.seconds >= minimum }.reduce(into: []) { list, visit in
            if let last = list.last, last.app == visit.app, visit.start - last.end < minimum {
                list[list.count - 1].end = visit.end
            } else {
                list.append(visit)
            }
        }
    }
}
