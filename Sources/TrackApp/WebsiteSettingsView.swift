import SwiftUI

struct WebsiteSettingsView: View {
    @ObservedObject var browserTab: BrowserTab
    @ObservedObject var activities: ActivityStore
    private let installed = BrowserTab.browsers.filter {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.id) != nil
    }

    var body: some View {
        Form {
            Section {
                ForEach(installed) { browser in
                    Toggle(isOn: isEnabled(browser.id)) {
                        Text(browser.name)
                        if browserTab.enabled.contains(browser.id), browserTab.refused.contains(browser.id) {
                            Label("macOS blocks this. Allow it under Automation in System Settings.",
                                  systemImage: "exclamationmark.triangle")
                        } else if !browser.hidesPrivateWindows {
                            Text("Private windows are saved too, because this browser doesn't report them.")
                        }
                    }
                }
                if !browserTab.enabled.isDisjoint(with: browserTab.refused) {
                    Button("Open System Settings...") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                    }
                }
            } header: {
                Text("Track websites in")
            } footer: {
                Text("macOS asks once per browser. Links stay on this Mac, without anything after ? or #.")
                    .foregroundStyle(.secondary)
            }
            Section {
                ForEach(activities.rules, id: \.self) { rule in
                    LabeledContent {
                        Button("Remove", role: .destructive) { activities.remove(rule) }
                    } label: {
                        Text("\(rule.name), \(rule.category.name)")
                        Text(rule.text.isEmpty ? rule.host : "\(rule.host), links with \"\(rule.text)\"")
                    }
                }
                if activities.rules.isEmpty { Text("None yet").foregroundStyle(.secondary) }
            } header: {
                Text("Your activities")
            } footer: {
                Text("Add one from the Websites list in Reports. Code review, mail and local development are built in.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func isEnabled(_ id: String) -> Binding<Bool> {
        Binding { browserTab.enabled.contains(id) } set: {
            if $0 { browserTab.enabled.insert(id) } else { browserTab.enabled.remove(id) }
        }
    }
}
