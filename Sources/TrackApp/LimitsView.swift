import SwiftUI

struct LimitsView: View {
    @ObservedObject var limits: LimitStore
    @ObservedObject var store: DataStore

    private static let choices = [15, 30, 45, 60, 90, 120, 180, 240, 300, 360, 480]

    var body: some View {
        Form {
            Section {
                ForEach(AppCategory.allCases) { category in
                    picker(category.name, selection: $limits.goals[category.rawValue])
                }
            } header: {
                Text("Daily goals")
            } footer: {
                Text("Progress shows in the menu bar summary.").foregroundStyle(.secondary)
            }
            Section {
                ForEach(apps, id: \.id) { app in
                    picker(app.name, selection: $limits.limits[app.id])
                }
            } header: {
                Text("Daily app limits")
            } footer: {
                Text("Past the limit, the timer turns red and you get one notification that day. Nothing is blocked.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func picker(_ name: String, selection: Binding<Int?>) -> some View {
        Picker(name, selection: selection) {
            Text("Off").tag(Int?.none)
            ForEach(Self.choices, id: \.self) { Text(TimeText.short(TimeInterval($0 * 60))).tag(Optional($0)) }
        }
    }

    /// Every app with saved time, by name.
    private var apps: [(id: String, name: String)] {
        var names: [String: String] = [:]
        for day in store.days.values {
            for (id, record) in day { names[id] = record.appName }
        }
        return names.map { (id: $0.key, name: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
