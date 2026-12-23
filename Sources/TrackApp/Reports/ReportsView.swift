import Charts
import SwiftUI

struct ReportsView: View {
    enum Page: String, CaseIterable, Identifiable {
        case overview = "Overview", timeline = "Timeline"
        var id: Self { self }
    }

    let store: DataStore
    let categories: CategoryStore
    let activities: ActivityStore
    @ObservedObject var others: OtherDevices
    @State var page = Page.overview
    @State private var device = DeviceFilter.all

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Picker("Page", selection: $page) {
                    ForEach(Page.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                DevicePicker(others: others, selection: $device)
            }
            .labelsHidden()
            .fixedSize()
            .padding(.vertical, 12)
            Divider()
            switch page {
            case .overview: OverviewView(store: store, others: others, device: device, categories: categories, activities: activities)
            case .timeline: DayTimelineView(store: store, others: others, device: device, categories: categories, activities: activities)
            }
        }
        .frame(minWidth: 760, minHeight: 480)
    }
}

/// Shown once another device has synced.
struct DevicePicker: View {
    @ObservedObject var others: OtherDevices
    @Binding var selection: DeviceFilter

    var body: some View {
        if !others.names.isEmpty {
            Picker("Device", selection: $selection) {
                Text("All devices").tag(DeviceFilter.all)
                Text("This Mac").tag(DeviceFilter.thisMac)
                ForEach(others.names.sorted { $0.value < $1.value }, id: \.key) { Text($0.value).tag(DeviceFilter.other($0.key)) }
            }
        }
    }
}

private struct OverviewView: View {
    @ObservedObject var store: DataStore
    @ObservedObject var others: OtherDevices
    let device: DeviceFilter
    @ObservedObject var categories: CategoryStore
    @ObservedObject var activities: ActivityStore
    @State private var filter = ReportFilter(days: ReportFilter.Preset.today.days(today: Date()))

    var body: some View {
        let usage = DeviceUsage(store: store, others: others, filter: device), keys = filter.dayKeys
        let report = Report(
            days: Dictionary(uniqueKeysWithValues: keys.map { ($0, usage.records(on: $0)) }), filter: filter,
            category: categories.category, links: usage.linkHours, activity: activities.activity, overlap: usage.overlap)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                filters
                if report.incompleteDays > 0 { incompleteNote(report.incompleteDays) }
                HStack(alignment: .top, spacing: 40) {
                    number("Total", TimeText.short(report.total))
                    number("Daily average", TimeText.short(report.average))
                        .help("Average of the days with usage")
                    number("Busiest hour", report.busiestHour.map(TimeText.hour) ?? "None")
                }
                if report.overlap >= 60 {
                    Label("\(TimeText.short(report.overlap)) on two devices at once counts once in the total. The chart and apps show it in full.",
                          systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
                if report.total > 0 {
                    UsageChart(report: report, isSingleDay: filter.isSingleDay) { day in
                        filter.days = day...day
                    }
                    apps(report.apps)
                    WebsitesList(
                        report: WebsiteReport(links: keys.map(usage.linkHours), hours: filter.hours,
                                              activity: activities.activity),
                        activities: activities)
                } else {
                    ContentUnavailableView("No usage here", systemImage: "chart.bar",
                                           description: Text("Pick other days or hours."))
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Filters

    private var filters: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Period", selection: preset) {
                ForEach(ReportFilter.Preset.allCases) { Text($0.rawValue).tag(Optional($0)) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            HStack(spacing: 16) {
                DatePicker("From", selection: firstDay, in: ...Date(), displayedComponents: .date)
                DatePicker("to", selection: lastDay, in: ...Date(), displayedComponents: .date)
                Divider().frame(height: 18)
                hourPicker("Between", selection: firstHour, hours: 0...23)
                hourPicker("and", selection: endHour, hours: 1...24)
                if !filter.isAllDay {
                    Button("All day") { filter.hours = 0..<24 }
                }
            }
            .fixedSize()
        }
    }

    private func hourPicker(_ title: String, selection: Binding<Int>, hours: ClosedRange<Int>) -> some View {
        Picker(title, selection: selection) {
            ForEach(hours, id: \.self) { Text($0 == 24 ? "Midnight" : TimeText.hour($0)).tag($0) }
        }
    }

    /// Nil, so nothing is highlighted, for dates that match no preset.
    private var preset: Binding<ReportFilter.Preset?> {
        Binding {
            ReportFilter.Preset.allCases.first { $0.days(today: Date()) == filter.days }
        } set: { preset in
            if let preset { filter.days = preset.days(today: Date()) }
        }
    }

    private var firstDay: Binding<Date> {
        Binding { filter.days.lowerBound } set: {
            let day = Calendar.current.startOfDay(for: $0)
            filter.days = day...max(day, filter.days.upperBound)
        }
    }

    private var lastDay: Binding<Date> {
        Binding { filter.days.upperBound } set: {
            let day = Calendar.current.startOfDay(for: $0)
            filter.days = min(day, filter.days.lowerBound)...day
        }
    }

    private var firstHour: Binding<Int> {
        Binding { filter.hours.lowerBound } set: { filter.hours = $0..<max($0 + 1, filter.hours.upperBound) }
    }

    private var endHour: Binding<Int> {
        Binding { filter.hours.upperBound } set: { filter.hours = min($0 - 1, filter.hours.lowerBound)..<$0 }
    }

    // MARK: - Numbers and apps

    private func incompleteNote(_ days: Int) -> some View {
        Label(
            filter.isSingleDay
                ? "Some time on this day was saved without hours, so it is missing from the hourly view."
                : "Some time on \(days) \(days == 1 ? "day" : "days") was saved without hours, so it is left out here.",
            systemImage: "info.circle"
        )
        .foregroundStyle(.secondary)
    }

    private func number(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).foregroundStyle(.secondary)
            Text(value).font(.system(size: 28, weight: .bold)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func apps(_ apps: [Report.App]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Apps").font(.headline)
            ForEach(apps) { app in
                HStack(spacing: 12) {
                    Image(nsImage: DataStore.icon(for: app.id) ?? NSWorkspace.shared.icon(for: .application))
                        .resizable()
                        .frame(width: 20, height: 20)
                        .accessibilityHidden(true)
                    Text(app.name).lineLimit(1).frame(width: 150, alignment: .leading)
                    GeometryReader { space in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(app.category.color)
                            .frame(width: max(2, space.size.width * app.seconds / apps[0].seconds))
                    }
                    .frame(height: 8)
                    .accessibilityHidden(true)
                    Text(TimeText.short(app.seconds))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 70, alignment: .trailing)
                    Picker("Category of \(app.name)", selection: category(of: app.id)) {
                        ForEach(AppCategory.allCases) { Text($0.name).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }
            }
        }
    }

    private func category(of id: String) -> Binding<AppCategory> {
        Binding { categories.category(for: id) } set: { categories.set($0, for: id) }
    }
}

/// Holds its own hover state, so moving the pointer redraws only the chart.
private struct UsageChart: View {
    let report: Report
    let isSingleDay: Bool
    var open: (Date) -> Void
    @State private var hoveredID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                ForEach(AppCategory.allCases) { category in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 3).fill(category.color).frame(width: 10, height: 10)
                        Text(category.name)
                    }
                }
                Spacer()
                Text(readout).foregroundStyle(.secondary).monospacedDigit()
            }
            chart.frame(height: 240)
        }
    }

    private var chart: some View {
        // Minutes read better than fractions of an hour while every bar is short.
        let inHours = (report.bars.map(\.total).max() ?? 0) >= 2 * 3600
        return Chart(report.bars) { bar in
            ForEach(AppCategory.allCases) { category in
                if let seconds = bar.seconds[category] {
                    BarMark(x: .value("Time", bar.id), y: .value("Usage", seconds / (inHours ? 3600 : 60)), width: .ratio(0.7))
                        .foregroundStyle(category.color)
                        .opacity(hoveredID == nil || hoveredID == bar.id ? 1 : 0.5)
                        .accessibilityLabel("\(label(bar)), \(category.name)")
                        .accessibilityValue(TimeText.short(seconds))
                }
            }
        }
        .chartXScale(domain: report.bars.map(\.id))
        .chartXAxis {
            AxisMarks(values: ticks.map(\.id)) { value in
                AxisValueLabel {
                    if let id = value.as(String.self), let bar = report.bars.first(where: { $0.id == id }) {
                        Text(tick(bar)).fixedSize()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel { if let y = value.as(Double.self) { Text("\(y.formatted())\(inHours ? "h" : "m")") } }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { space in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active(let point) = phase { hoveredID = bar(at: point, proxy, space)?.id } else { hoveredID = nil }
                    }
                    .onTapGesture { point in
                        if case .day(let day)? = bar(at: point, proxy, space)?.span { open(day) }
                    }
            }
        }
    }

    private func bar(at point: CGPoint, _ proxy: ChartProxy, _ space: GeometryProxy) -> Report.Bar? {
        guard let plot = proxy.plotFrame,
              let id = proxy.value(atX: point.x - space[plot].minX, as: String.self) else { return nil }
        return report.bars.first { $0.id == id }
    }

    /// At most about 10 labels, so they never overlap.
    private var ticks: [Report.Bar] {
        let step = max(1, Int((Double(report.bars.count) / 10).rounded(.up)))
        return stride(from: 0, to: report.bars.count, by: step).map { report.bars[$0] }
    }

    private func tick(_ bar: Report.Bar) -> String {
        switch bar.span {
        case .hour(let hour): TimeText.hour(hour)
        case .day(let day):
            report.bars.count <= 7 ? day.formatted(.dateTime.weekday()) : day.formatted(.dateTime.month().day())
        }
    }

    private func label(_ bar: Report.Bar) -> String {
        switch bar.span {
        case .hour(let hour): "\(TimeText.hour(hour)) to \(TimeText.hour(hour + 1))"
        case .day(let day): day.formatted(.dateTime.weekday().month().day())
        }
    }

    private var readout: String {
        guard let bar = report.bars.first(where: { $0.id == hoveredID }) else {
            return isSingleDay ? "" : "Click a day to see its hours"
        }
        return "\(label(bar)): \(TimeText.short(bar.total))"
    }
}
