import Foundation

struct ReportFilter: Equatable {
    enum Preset: String, CaseIterable, Identifiable {
        case today = "Today", yesterday = "Yesterday", last7Days = "Last 7 days", last30Days = "Last 30 days"

        var id: Self { self }

        func days(today: Date) -> ClosedRange<Date> {
            let calendar = Calendar.current, today = calendar.startOfDay(for: today)
            func before(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: today)! }
            switch self {
            case .today: return today...today
            case .yesterday: return before(1)...before(1)
            case .last7Days: return before(6)...today
            case .last30Days: return before(29)...today
            }
        }
    }

    /// First and last day, both at the start of the day.
    var days: ClosedRange<Date>
    /// Hours of the day, without the end hour.
    var hours: Range<Int> = 0..<24

    var isSingleDay: Bool { days.lowerBound == days.upperBound }
    var isAllDay: Bool { hours == 0..<24 }
}

/// Usage in a range of days and hours.
struct Report {
    struct App: Identifiable {
        let id: String
        var name: String
        var seconds: Double
        let category: AppCategory
    }

    struct Bar: Identifiable {
        enum Span { case day(Date), hour(Int) }

        let id: String
        let span: Span
        var seconds: [AppCategory: Double] = [:]
        var total: Double { seconds.values.reduce(0, +) }
    }

    private(set) var total = 0.0
    /// Per day that has usage, so days before TrackApp was installed don't lower it.
    private(set) var average = 0.0
    private(set) var busiestHour: Int?
    private(set) var apps: [App] = []
    /// One per day, or one per hour when the range is a single day.
    private(set) var bars: [Bar] = []
    /// Days whose time is partly or fully missing here, because it was saved without hours.
    private(set) var incompleteDays = 0

    init(days: [String: [String: UsageRecord]], filter: ReportFilter, category: (String) -> AppCategory) {
        let calendar = Calendar.current
        var apps: [String: App] = [:], hourTotals: [Int: Double] = [:], daysWithUsage = 0
        if filter.isSingleDay {
            bars = filter.hours.map { Bar(id: String($0), span: .hour($0)) }
        }

        var day = filter.days.lowerBound
        while day <= filter.days.upperBound {
            let key = DataStore.dayString(for: day)
            var bar = Bar(id: key, span: .day(day)), isIncomplete = false
            for (id, record) in days[key] ?? [:] {
                let hours = record.hours ?? [:], category = category(id)
                let inRange = hours.filter { filter.hours.contains($0.key) }
                // Without a time filter the day's total is right even when hours are missing.
                let seconds = filter.isAllDay ? record.seconds : Double(inRange.values.reduce(0, +))
                if record.seconds - Double(hours.values.reduce(0, +)) > 60 { isIncomplete = true }
                for (hour, value) in inRange {
                    hourTotals[hour, default: 0] += Double(value)
                    if filter.isSingleDay {
                        bars[hour - filter.hours.lowerBound].seconds[category, default: 0] += Double(value)
                    }
                }
                guard seconds > 0 else { continue }
                bar.seconds[category, default: 0] += seconds
                apps[id, default: App(id: id, name: "", seconds: 0, category: category)].seconds += seconds
                apps[id]?.name = record.appName
            }
            if bar.total > 0 { daysWithUsage += 1 }
            total += bar.total
            if isIncomplete, filter.isSingleDay || !filter.isAllDay { incompleteDays += 1 }
            if !filter.isSingleDay { bars.append(bar) }
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }

        average = daysWithUsage > 0 ? total / Double(daysWithUsage) : 0
        busiestHour = hourTotals.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        self.apps = apps.values.sorted { ($0.seconds, $1.name) > ($1.seconds, $0.name) }
    }
}
