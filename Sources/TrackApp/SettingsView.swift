import SwiftUI

struct SettingsView: View {
    let state: HUDState
    let limits: LimitStore
    let store: DataStore
    let browserTab: BrowserTab
    let activities: ActivityStore
    let sync: NotionSync
    let phone: PhoneUsage
    @State var page = Page.timer

    enum Page: String, CaseIterable, Identifiable {
        case timer = "Timer", limits = "Goals and Limits", websites = "Websites", sync = "Sync", phone = "Phone"
        var id: Self { self }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $page) {
                ForEach(Page.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.top, 16)
            switch page {
            case .timer: TimerSettingsView(state: state)
            case .limits: LimitsView(limits: limits, store: store)
            case .websites: WebsiteSettingsView(browserTab: browserTab, activities: activities)
            case .sync: SyncSettingsView(sync: sync)
            case .phone: PhoneSettingsView(phone: phone)
            }
        }
        .frame(width: 520, height: 690)
    }
}

private struct TimerSettingsView: View {
    @ObservedObject var state: HUDState

    private static let columns = ["left", "center", "right"], rows = ["Top", "Middle", "Bottom"]

    var body: some View {
        Form {
            Section("Timer") {
                LabeledContent("Size") {
                    HStack {
                        Slider(value: $state.settings.size, in: TimerSettings.sizeRange, step: 1) { Text("Size") }
                            .labelsHidden()
                        value("\(Int(state.settings.size)) pt")
                    }
                }
                Picker("Font", selection: $state.settings.font) {
                    ForEach(TimerSettings.FontStyle.allCases, id: \.self) { font in
                        Text(font.rawValue.capitalized).fontDesign(font.design)
                    }
                }
                Picker("Shows", selection: $state.settings.layout) {
                    Text("Full").tag(TimerSettings.Layout.full)
                    Text("Compact").tag(TimerSettings.Layout.compact)
                    Text("Time only").tag(TimerSettings.Layout.timeOnly)
                }
                .pickerStyle(.segmented)
                LabeledContent("Opacity") {
                    HStack {
                        Slider(value: $state.settings.opacity, in: TimerSettings.opacityRange) { Text("Opacity") }
                            .labelsHidden()
                        value("\(Int((state.settings.opacity * 100).rounded()))%")
                    }
                }
                Toggle("Show seconds", isOn: $state.settings.showsSeconds)
                Toggle("Show this session", isOn: $state.settings.showsSession)
            }
            Section {
                LabeledContent("Spot") { spots }
                Picker("Place", selection: $state.settings.isOutside) {
                    Text("Inside the window").tag(false)
                    Text("Outside the window").tag(true)
                }
            } header: {
                Text("Position")
            } footer: {
                Text("You can also drag the timer. It keeps that spot in every window.")
                    .foregroundStyle(.secondary)
            }
            Button("Restore Defaults") {
                state.settings = TimerSettings()
                state.placement = .standard
                state.isCollapsed = false
            }
        }
        .formStyle(.grouped)
    }

    private var spots: some View {
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(0..<3) { row in
                GridRow {
                    ForEach(0..<3) { column in
                        spot(HUDPlacement(x: CGFloat(column) / 2, y: CGFloat(row) / 2),
                             name: "\(Self.rows[row]) \(Self.columns[column])")
                    }
                }
            }
        }
    }

    private func spot(_ placement: HUDPlacement, name: String) -> some View {
        let isOn = state.placement == placement
        return Button { state.placement = placement } label: {
            Capsule()
                .fill(isOn ? Color.white : Color.secondary)
                .frame(width: 14, height: 6)
                .frame(width: 44, height: 28)
                .background(isOn ? Color.accentColor : Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func value(_ text: String) -> some View {
        Text(text).monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
    }
}
