import Charts
import SwiftUI

@MainActor
enum TodaySummary {
    struct Hour: Identifiable {
        let hour: Int
        let seconds: Double
        var id: Int { hour }
    }

    static func difference(today: TimeInterval, yesterday: TimeInterval) -> String? {
        guard yesterday > 0 else { return nil }
        let difference = today - yesterday
        guard abs(difference) >= 60 else { return "Same as yesterday" }
        return "\(TimeText.short(abs(difference))) \(difference > 0 ? "more" : "less") than all of yesterday"
    }

    static func seconds(
        in category: AppCategory, _ usages: some Sequence<UsageTracker.AppUsage>, visits: [Visit] = [],
        of categoryOf: (String) -> AppCategory, activity: (String) -> Activity = { Activity(name: $0, category: .browsing) }
    ) -> TimeInterval {
        var links: [String: [String: Int]] = [:]
        for visit in visits { if let link = visit.link { links[visit.app, default: [:]][link, default: 0] += visit.seconds } }
        return usages.reduce(0) {
            $0 + (Activity.split($1.seconds, own: categoryOf($1.id), links: links[$1.id] ?? [:], activity: activity)[category] ?? 0)
        }
    }

    /// Today's apps here, plus the same day on other devices.
    static func merge(_ usages: [String: UsageTracker.AppUsage], _ others: [DeviceDay]) -> [UsageTracker.AppUsage] {
        others.reduce(into: usages) { usages, day in
            for (id, app) in day.apps {
                var usage = usages[id] ?? UsageTracker.AppUsage(id: id, name: app.name, icon: DataStore.icon(for: id), seconds: 0)
                usage.seconds += TimeInterval(app.seconds)
                usage.hours.merge(app.hours.mapValues(TimeInterval.init), uniquingKeysWith: +)
                usages[id] = usage
            }
        }.map(\.value)
    }

    /// All apps together, from the first used hour to now, and never fewer than 8 hours.
    static func hours(_ apps: [[Int: TimeInterval]], now: Int) -> [Hour] {
        let totals = apps.reduce(into: [:]) { $0.merge($1, uniquingKeysWith: +) }
        let first = min(totals.keys.min() ?? now, max(0, now - 7))
        return (first...max(now, first + 7)).map { Hour(hour: $0, seconds: totals[$0] ?? 0) }
    }
}

/// The panel under the menu bar icon.
struct TodaySummaryView: View {
    @ObservedObject var tracker: UsageTracker
    @ObservedObject var hudState: HUDState
    let limits: LimitStore
    let categories: CategoryStore
    let activities: ActivityStore
    let store: DataStore
    @ObservedObject var others: OtherDevices
    var openReports: () -> Void
    var openSettings: () -> Void
    @State private var hoveredHour: Int?
    @State private var device = DeviceFilter.all

    var body: some View {
        let devices = DeviceUsage(store: store, others: others, filter: device), today = DataStore.dayString()
        let otherDays = devices.otherDays(on: today)
        let visits = (devices.includesThisMac ? tracker.visits : []) + DeviceUsage.visits(otherDays)
        let usages = TodaySummary.merge(devices.includesThisMac ? tracker.usages : [:], otherDays)
        let overlap = otherDays.isEmpty ? 0 : DeviceUsage.overlap(visits).values.reduce(0, +)
        let total = max(0, usages.reduce(0) { $0 + $1.seconds } - TimeInterval(overlap))
        let yesterday = DataStore.dayString(for: Calendar.current.date(byAdding: .day, value: -1, to: Date())!)
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("Today").font(.headline).foregroundStyle(.secondary)
                    Spacer()
                    DevicePicker(others: others, selection: $device).labelsHidden().fixedSize()
                }
                Text(TimeText.short(total)).font(.system(size: 36, weight: .bold)).monospacedDigit()
                if let split = devices.split(on: today, thisMac: tracker.totalSeconds) {
                    Text(split).foregroundStyle(.secondary)
                }
                if let text = TodaySummary.difference(today: total, yesterday: devices.screenSeconds(on: yesterday)) {
                    Text(text).foregroundStyle(.secondary)
                }
            }
            byHour(TodaySummary.hours(usages.map(\.hours), now: Calendar.current.component(.hour, from: Date())))
            topApps(usages.sorted { $0.seconds > $1.seconds }.prefix(5))
            if !limits.goals.isEmpty { goals(usages, visits) }
            Divider()
            Toggle("Floating timer", isOn: $hudState.isVisible)
                .toggleStyle(.switch)
            HStack {
                Button("Reports...", action: openReports)
                Button("Settings...", action: openSettings)
            }
        }
        .padding(18)
        .frame(width: 300)
    }

    private func byHour(_ hours: [TodaySummary.Hour]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("By hour").font(.headline)
                Spacer()
                if let hour = hours.first(where: { $0.hour == hoveredHour }) {
                    Text("\(TimeText.hour(hour.hour)): \(TimeText.short(hour.seconds))")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Chart(hours) { hour in
                // The hour that repeats when clocks go back can hold more than 60 minutes.
                BarMark(x: .value("Hour", String(hour.hour)), y: .value("Minutes", min(60, hour.seconds / 60)), width: .ratio(0.7))
                    .foregroundStyle(AppCategory.coding.color)
                    .opacity(hoveredHour == nil || hoveredHour == hour.hour ? 1 : 0.5)
                    .accessibilityLabel(TimeText.hour(hour.hour))
                    .accessibilityValue(TimeText.short(hour.seconds))
            }
            .chartXScale(domain: hours.map { String($0.hour) })
            .chartYScale(domain: 0...60)
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: stride(from: 0, to: hours.count, by: max(1, hours.count / 4)).map { String(hours[$0].hour) }) { value in
                    AxisValueLabel {
                        if let hour = value.as(String.self).flatMap(Int.init) { Text(TimeText.hour(hour)).fixedSize() }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { space in
                    Rectangle().fill(.clear).contentShape(Rectangle()).onContinuousHover { phase in
                        guard case .active(let point) = phase, let plot = proxy.plotFrame else { return hoveredHour = nil }
                        hoveredHour = proxy.value(atX: point.x - space[plot].minX, as: String.self).flatMap(Int.init)
                    }
                }
            }
            .frame(height: 90)
        }
    }

    private func goals(_ usages: [UsageTracker.AppUsage], _ visits: [Visit]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Goals").font(.headline)
            ForEach(AppCategory.allCases) { category in
                if let minutes = limits.goals[category.rawValue] {
                    let goal = TimeInterval(minutes * 60)
                    let done = TodaySummary.seconds(
                        in: category, usages, visits: visits,
                        of: categories.category, activity: activities.activity)
                    ProgressView(value: min(done, goal), total: goal) {
                        HStack {
                            Text(category.name)
                            Spacer()
                            if done >= goal { Image(systemName: "checkmark.circle.fill").accessibilityLabel("Reached") }
                            Text("\(TimeText.short(done)) of \(TimeText.short(goal))").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    .tint(category.color)
                }
            }
        }
    }

    private func topApps(_ apps: ArraySlice<UsageTracker.AppUsage>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Top apps").font(.headline)
            if apps.isEmpty { Text("Nothing tracked yet").foregroundStyle(.secondary) }
            ForEach(apps) { app in
                HStack(spacing: 8) {
                    Image(nsImage: app.icon ?? NSWorkspace.shared.icon(for: .application))
                        .resizable()
                        .frame(width: 18, height: 18)
                        .accessibilityHidden(true)
                    Text(app.name).lineLimit(1)
                    Spacer()
                    Text(TimeText.short(app.seconds)).monospacedDigit().foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
