import SwiftUI

struct PhoneSettingsView: View {
    @ObservedObject var phone: PhoneUsage

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $phone.isOn) {
                    Text("Track my iPhone and iPad")
                    Text("Turn it on only on a Mac with the same Apple Account.")
                }
            } footer: {
                Text("Needs \"Share Across Devices\" in Settings, Screen Time, on the phone and on this Mac. The numbers arrive through iCloud, sometimes hours later.")
                    .foregroundStyle(.secondary)
            }
            switch phone.status {
            case .off: EmptyView()
            case .needsAccess: access
            case .noDevices: Section { Text("No iPhone or iPad found yet").foregroundStyle(.secondary) }
            case .done: devices
            }
        }
        .formStyle(.grouped)
        .task { await phone.refresh() }
    }

    private var access: some View {
        Section {
            Label("macOS doesn't allow this yet", systemImage: "exclamationmark.triangle")
            Button("Open System Settings...") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
            }
        } header: {
            Text("Full Disk Access")
        } footer: {
            Text("Turn on TrackApp in the list, then quit and open TrackApp again. This lets it read almost all your files, because macOS offers nothing narrower. It opens only the usage of your devices.")
                .foregroundStyle(.secondary)
        }
    }

    private var devices: some View {
        Section {
            ForEach(phone.devices) { device in
                LabeledContent {
                    Text(device.lastUsed.map { "Last used \(Self.time($0))" } ?? "No time yet")
                } label: {
                    NameField(name: device.name) { phone.rename(device.id, to: $0) }
                }
            }
        } header: {
            Text("Devices")
        } footer: {
            Text("Click a name to change it.").foregroundStyle(.secondary)
        }
    }

    private static func time(_ date: Date) -> String {
        date.formatted(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .shortened)
    }
}

/// Saves when the user is done, not on every key.
private struct NameField: View {
    @State var name: String
    let save: (String) -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Name", text: $name)
            .labelsHidden()
            .focused($isFocused)
            .onSubmit { save(name) }
            .onChange(of: isFocused) { if !isFocused { save(name) } }
    }
}
