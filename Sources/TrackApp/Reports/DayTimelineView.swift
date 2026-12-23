import SwiftUI

/// One day from left to right, with a row per app, and the same day as a list.
struct DayTimelineView: View {
    @ObservedObject var store: DataStore
    @ObservedObject var others: OtherDevices
    let device: DeviceFilter
    @ObservedObject var categories: CategoryStore
    @ObservedObject var activities: ActivityStore
    @State private var day = Calendar.current.startOfDay(for: Date())
    @State private var showsShortVisits = false

    var body: some View {
        let key = DataStore.dayString(for: day), usage = DeviceUsage(store: store, others: others, filter: device)
        let records = usage.records(on: key)
        let timeline = DayTimeline(
            visits: usage.visits(on: key), names: records.mapValues(\.appName), category: categories.category,
            activity: activities.activity
        )
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                dayPicker
                if timeline.rows.isEmpty {
                    ContentUnavailableView("No timeline for this day", systemImage: "calendar.day.timeline.left",
                                           description: Text("Visit times are saved from the day you installed this version."))
                } else {
                    totals(timeline, usage, key, records.values.reduce(0) { $0 + $1.seconds })
                    TimelineChart(timeline: timeline).id(key)
                    list(timeline)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var dayPicker: some View {
        HStack(spacing: 8) {
            Button { move(-1) } label: { Image(systemName: "chevron.left") }
                .help("Previous day")
                .accessibilityLabel("Previous day")
            DatePicker("Day", selection: Binding { day } set: { day = Calendar.current.startOfDay(for: $0) },
                       in: ...Date(), displayedComponents: .date)
                .labelsHidden()
            Button { move(1) } label: { Image(systemName: "chevron.right") }
                .help("Next day")
                .accessibilityLabel("Next day")
                .disabled(Calendar.current.isDateInToday(day))
            Text(day.formatted(.dateTime.weekday(.wide).month().day())).font(.headline).padding(.leading, 8)
        }
    }

    private func move(_ days: Int) {
        day = Calendar.current.date(byAdding: .day, value: days, to: day)!
    }

    private func totals(_ timeline: DayTimeline, _ usage: DeviceUsage, _ key: String, _ total: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(TimeText.short(usage.screenSeconds(on: key))).font(.system(size: 28, weight: .bold)).monospacedDigit()
            if let split = usage.split(on: key, thisMac: store.totalSeconds(on: day)) {
                Text(split).foregroundStyle(.secondary)
            }
            Text("First used \(TimeText.time(timeline.start)), last \(TimeText.time(timeline.end))")
                .foregroundStyle(.secondary)
            let missing = total - TimeInterval(timeline.rows.reduce(0) { $0 + $1.seconds })
            if missing > 60 {
                Label("\(TimeText.short(missing)) of this day was saved without visit times, so it is missing below.",
                      systemImage: "info.circle")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func list(_ timeline: DayTimeline) -> some View {
        let names = Dictionary(uniqueKeysWithValues: timeline.rows.map { ($0.id, $0) })
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("In order").font(.headline)
                Spacer()
                Toggle("Show visits under a minute", isOn: $showsShortVisits)
            }
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(Array(timeline.list(hidingUnder: showsShortVisits ? 0 : 60).enumerated()), id: \.offset) { _, visit in
                    HStack(spacing: 12) {
                        Text("\(TimeText.time(visit.start)) to \(TimeText.time(visit.end))")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 160, alignment: .leading)
                        RoundedRectangle(cornerRadius: 3)
                            .fill((timeline.activity(of: visit)?.category ?? names[[visit.app, visit.device]]?.category ?? .other).color)
                            .frame(width: 10, height: 10)
                            .accessibilityHidden(true)
                        Text(names[[visit.app, visit.device]]?.name ?? visit.app).lineLimit(1)
                        if let activity = timeline.activity(of: visit) {
                            Text(activity.name).lineLimit(1).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let device = visit.device { Text(device).lineLimit(1).foregroundStyle(.secondary) }
                        Text(TimeText.brief(visit.seconds)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Holds its own hover and zoom state, so moving the pointer redraws only the chart.
private struct TimelineChart: View {
    let timeline: DayTimeline
    @State private var zoom = 1.0
    @State private var hovered: (row: Int, visit: Visit)?
    @State private var availableWidth: CGFloat = 0

    private static let rowHeight: CGFloat = 26, axisHeight: CGFloat = 20

    /// Whole hours around the day's visits.
    private var span: Range<Int> {
        let calendar = Calendar.current
        func hour(_ time: Int) -> Date {
            calendar.dateInterval(of: .hour, for: Date(timeIntervalSince1970: TimeInterval(time)))!.start
        }
        let end = calendar.date(byAdding: .hour, value: 1, to: hour(max(timeline.start, timeline.end - 1)))!
        return Int(hour(timeline.start).timeIntervalSince1970)..<Int(end.timeIntervalSince1970)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(readout).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                Spacer()
                Slider(value: $zoom, in: 1...12) { Text("Zoom") }.frame(width: 180)
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(timeline.rows) { row in
                        HStack(spacing: 8) {
                            Image(nsImage: DataStore.icon(for: row.app) ?? NSWorkspace.shared.icon(for: .application))
                                .resizable()
                                .frame(width: 16, height: 16)
                                .accessibilityHidden(true)
                            Text(row.name).lineLimit(1).layoutPriority(1)
                            if let device = row.device { Text(device).lineLimit(1).foregroundStyle(.secondary) }
                            Spacer(minLength: 4)
                            Text(TimeText.brief(row.seconds)).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                        }
                        .frame(height: Self.rowHeight)
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(width: 240)
                ScrollView(.horizontal) {
                    plot.frame(width: max(1, availableWidth * zoom),
                               height: Self.rowHeight * CGFloat(timeline.rows.count) + Self.axisHeight)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
            }
        }
    }

    private var plot: some View {
        let span = span
        return GeometryReader { space in
            let perSecond = space.size.width / CGFloat(span.count)
            Canvas { context, size in
                drawHours(context, size, span: span, perSecond: perSecond)
                for (index, row) in timeline.rows.enumerated() {
                    let y = CGFloat(index) * Self.rowHeight + 5
                    for visit in row.visits {
                        // Short visits stay visible at any zoom.
                        let block = CGRect(x: CGFloat(visit.start - span.lowerBound) * perSecond, y: y,
                                           width: max(1.5, CGFloat(visit.seconds) * perSecond), height: Self.rowHeight - 10)
                        let isDimmed = hovered != nil && !(hovered?.row == index && hovered?.visit == visit)
                        context.fill(Path(roundedRect: block, cornerRadius: min(3, block.width / 2)),
                                     with: .color((timeline.activity(of: visit)?.category ?? row.category).color.opacity(isDimmed ? 0.5 : 1)))
                    }
                }
            }
            .onContinuousHover { phase in
                guard case .active(let point) = phase, perSecond > 0 else { return hovered = nil }
                let index = Int(point.y / Self.rowHeight)
                guard timeline.rows.indices.contains(index) else { return hovered = nil }
                hovered = timeline.rows[index]
                    .visit(at: span.lowerBound + Int(point.x / perSecond), tolerance: Int(4 / perSecond))
                    .map { (index, $0) }
            }
        }
        // The list below says the same in words.
        .accessibilityHidden(true)
    }

    private func drawHours(_ context: GraphicsContext, _ size: CGSize, span: Range<Int>, perSecond: CGFloat) {
        let hourWidth = 3600 * perSecond
        // Labels need about 50 points each.
        let step = max(1, Int((50 / hourWidth).rounded(.up)))
        for (index, time) in stride(from: span.lowerBound, to: span.upperBound, by: 3600).enumerated() {
            let x = CGFloat(time - span.lowerBound) * perSecond
            context.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height - Self.axisHeight)),
                         with: .color(.secondary.opacity(0.2)))
            guard index % step == 0 else { continue }
            let label = Date(timeIntervalSince1970: TimeInterval(time)).formatted(.dateTime.hour())
            context.draw(Text(label).font(.caption).foregroundStyle(.secondary),
                         at: CGPoint(x: x + 2, y: size.height - Self.axisHeight / 2), anchor: .leading)
        }
    }

    private var readout: String {
        guard let hovered, timeline.rows.indices.contains(hovered.row) else { return "Point at a block to see its times" }
        let visit = hovered.visit
        let name = [timeline.rows[hovered.row].name, timeline.activity(of: visit)?.name, visit.device].compactMap { $0 }.joined(separator: ", ")
        return "\(name), \(TimeText.time(visit.start)) to \(TimeText.time(visit.end)), \(TimeText.brief(visit.seconds))"
    }
}
