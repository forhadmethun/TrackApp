import SwiftUI

struct SyncSettingsView: View {
    @ObservedObject var sync: NotionSync
    @State private var token = ""
    @State private var page = ""
    @State private var device = Host.current().localizedName ?? ""
    @State private var includesWebsites = true
    @State private var isConnecting = false
    @State private var problem: String?

    var body: some View {
        Form {
            if let config = sync.config { connected(config) } else { form }
        }
        .formStyle(.grouped)
    }

    // MARK: - Before connecting

    @ViewBuilder
    private var form: some View {
        Section {
            SecureField("Notion token", text: $token, prompt: Text("Paste it here"))
            TextField("Notion page", text: $page, prompt: Text("Paste the page link"))
            TextField("Name of this Mac", text: $device, prompt: Text("Work"))
            Toggle(isOn: $includesWebsites) {
                Text("Include websites")
                Text("Sends site and activity names, never links.")
            }
        } header: {
            Text("Sync with your other Mac")
        } footer: {
            VStack(alignment: .leading, spacing: 10) {
                if let problem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                HStack {
                    Button("Connect", action: connect)
                        .keyboardShortcut(.defaultAction)
                        .disabled(isConnecting || token.isEmpty || page.isEmpty || device.isEmpty)
                    if isConnecting { ProgressView().controlSize(.small) }
                }
            }
        }
        Section {
            Text("1. Open Notion's connections page and create one with an API token.")
            Text("2. Make an empty Notion page. In its ••• menu, choose Connections and add yours.")
            Text("3. Paste the token and the page link above. Use the same two on your other Mac.")
            Button("Open Notion Connections...") {
                NSWorkspace.shared.open(URL(string: "https://app.notion.com/developers/connections")!)
            }
        } header: {
            Text("Set up")
        } footer: {
            Text("The token is kept in this Mac's Keychain. App names, sites and times are saved in your Notion.")
                .foregroundStyle(.secondary)
        }
    }

    private func connect() {
        isConnecting = true
        problem = nil
        Task {
            do {
                try await sync.connect(token: token.trimmingCharacters(in: .whitespacesAndNewlines), page: page,
                                       device: device, includesWebsites: includesWebsites)
                token = ""
                Task { await sync.sync() }
            } catch {
                problem = error.localizedDescription
            }
            isConnecting = false
        }
    }

    // MARK: - Connected

    private func connected(_ config: NotionSync.Config) -> some View {
        Section {
            LabeledContent("Status") { status }
            LabeledContent("This Mac", value: config.device)
            LabeledContent("Websites", value: config.includesWebsites ? "Included" : "Left out")
        } header: {
            Text("Notion")
        } footer: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button("Sync Now") { Task { await sync.sync(allDays: true) } }.disabled(isSyncing)
                    if let url = URL(string: config.page), url.scheme == "https" {
                        Button("Open in Notion") { NSWorkspace.shared.open(url) }
                    }
                    Button("Disconnect") { Task { await sync.disconnect() } }
                }
                Text("Disconnect removes the token and the other Mac's numbers from this Mac. Notion keeps its tables. To change the name or websites, disconnect and connect again.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var isSyncing: Bool {
        if case .syncing = sync.status { true } else { false }
    }

    @ViewBuilder
    private var status: some View {
        switch sync.status {
        case .waiting: Text("Waiting for the first sync")
        case .syncing(let left): Text(left > 0 ? "Syncing, \(left) rows left" : "Syncing")
        case .done(let date): Label("Synced at \(date.formatted(date: .omitted, time: .shortened))", systemImage: "checkmark.circle")
        case .failed(let message): Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
        }
    }
}
