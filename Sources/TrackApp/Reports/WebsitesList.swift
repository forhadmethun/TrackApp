import SwiftUI

/// Time per activity. Each one opens to show its links.
struct WebsitesList: View {
    let report: WebsiteReport
    let activities: ActivityStore
    @State private var opened: Set<Activity> = []
    @State private var naming: String?

    private static let maxLinks = 20

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Websites").font(.headline)
            if report.items.isEmpty {
                Text("No websites here. Turn on tracking per browser in Settings, Websites.").foregroundStyle(.secondary)
            }
            ForEach(report.items) { item in
                DisclosureGroup(isExpanded: isOpen(item.activity)) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(item.links.prefix(Self.maxLinks), id: \.link) { link, seconds in row(link, seconds) }
                        if item.links.count > Self.maxLinks {
                            Text("And \(item.links.count - Self.maxLinks) more").foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 8)
                } label: {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(item.activity.category.color)
                            .frame(width: 10, height: 10)
                            .accessibilityHidden(true)
                        Text(item.activity.name).lineLimit(1)
                        Text(item.activity.category.name).foregroundStyle(.secondary)
                        Spacer()
                        Text(TimeText.brief(item.seconds)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func row(_ link: String, _ seconds: Int) -> some View {
        HStack(spacing: 12) {
            if ActivityStore.isCode(link) {
                Text("Pages on another device").foregroundStyle(.secondary)
                Spacer()
            } else {
                Text(link).lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(link)
                Spacer()
                nameButton(link)
            }
            Text(TimeText.brief(seconds)).monospacedDigit().foregroundStyle(.secondary).frame(width: 70, alignment: .trailing)
        }
        .controlSize(.small)
    }

    private func nameButton(_ link: String) -> some View {
        Button("Name Activity...") { naming = link }
                .popover(isPresented: Binding { naming == link } set: { if !$0 { naming = nil } }) {
                    ActivityForm(link: link, current: activities.activity(for: link)) {
                        activities.add($0)
                        naming = nil
                    }
                }
    }

    private func isOpen(_ activity: Activity) -> Binding<Bool> {
        Binding { opened.contains(activity) } set: { if $0 { opened.insert(activity) } else { opened.remove(activity) } }
    }
}

private struct ActivityForm: View {
    let link: String
    let save: (ActivityStore.Rule) -> Void
    @State private var name: String
    @State private var text = ""
    @State private var category: AppCategory

    init(link: String, current: Activity, save: @escaping (ActivityStore.Rule) -> Void) {
        self.link = link
        self.save = save
        _name = State(initialValue: current.name)
        _category = State(initialValue: current.category)
    }

    private var rule: ActivityStore.Rule {
        ActivityStore.Rule(host: ActivityStore.host(of: link), text: text.trimmingCharacters(in: .whitespaces),
                           name: name.trimmingCharacters(in: .whitespaces), category: category)
    }

    var body: some View {
        let rule = rule, matches = rule.matches(link, host: rule.host)
        Form {
            LabeledContent("Site", value: rule.host)
            TextField("Only links with", text: $text, prompt: Text("All of the site"))
            if !matches { Text("The link you picked doesn't contain this text.").foregroundStyle(.secondary) }
            TextField("Name", text: $name)
            Picker("Category", selection: $category) {
                ForEach(AppCategory.allCases) { Text($0.name).tag($0) }
            }
            Button("Save") { save(rule) }
                .keyboardShortcut(.defaultAction)
                .disabled(rule.name.isEmpty || !matches)
        }
        .padding(16)
        .frame(width: 320)
    }
}
